require("dotenv").config({
	path: require("path").join(__dirname, ".env")
});

const http = require("http");
const https = require("https");
const WebSocket = require("ws");

const PORT = Number(process.env.PORT || 8080);
const HOST = process.env.HOST || "0.0.0.0";

const CF_TURN_TOKEN_ID = process.env.CF_TURN_TOKEN_ID || "";
const CF_TURN_API_TOKEN = process.env.CF_TURN_API_TOKEN || "";
const CF_TURN_DEFAULT_TTL = Number(process.env.CF_TURN_DEFAULT_TTL || 86400);
const CF_TURN_MAX_TTL = Number(process.env.CF_TURN_MAX_TTL || 86400);
const CF_TURN_MIN_TTL = Number(process.env.CF_TURN_MIN_TTL || 60);
const CF_TURN_CACHE_SECONDS = Number(process.env.CF_TURN_CACHE_SECONDS || 25);
const FILTER_PORT_53 = String(process.env.CF_TURN_FILTER_PORT_53 || "true").toLowerCase() !== "false";

// Keepalive: the server pings every client regularly. This keeps proxies (like Codespaces port forwarding) from
// closing a quiet signaling connection, and lets us drop connections that have silently died.
const HEARTBEAT_INTERVAL_MS = Number(process.env.HEARTBEAT_INTERVAL_MS || 20000);
const HEARTBEAT_MAX_MISSED = Number(process.env.HEARTBEAT_MAX_MISSED || 3);

let cachedTurnPayload = null;
let cachedTurnPayloadAt = 0;

function writeJson(res, statusCode, payload) {
	res.writeHead(statusCode, {
		"Content-Type": "application/json",
		"Access-Control-Allow-Origin": "*",
		"Access-Control-Allow-Methods": "GET, OPTIONS",
		"Access-Control-Allow-Headers": "Content-Type, Authorization"
	});
	res.end(JSON.stringify(payload));
}

function sanitizeIceServers(rawIceServers) {
	if (!Array.isArray(rawIceServers)) {
		return [];
	}

	const out = [];
	const keptUrls = [];
	const droppedUrls = [];
	for (const entry of rawIceServers) {
		if (!entry || typeof entry !== "object") {
			continue;
		}

		let urls = [];
		if (Array.isArray(entry.urls)) {
			urls = entry.urls.map((v) => String(v));
		} else if (typeof entry.urls === "string") {
			urls = [entry.urls];
		}

		const receivedUrls = urls.slice();

		urls = urls.filter((url) => {
			if (url.startsWith("stun:")) {
				return true;
			}
			if (!url.startsWith("turn:")) {
				return false;
			}
			return url.includes("transport=udp");
		});

		if (FILTER_PORT_53) {
			urls = urls.filter((url) => !url.includes(":53?"));
		}

		keptUrls.push(...urls);
		droppedUrls.push(...receivedUrls.filter((url) => !urls.includes(url)));

		if (urls.length === 0) {
			continue;
		}

		const normalized = { urls };
		if (entry.username) {
			normalized.username = String(entry.username);
		}
		if (entry.credential) {
			normalized.credential = String(entry.credential);
		}
		out.push(normalized);
	}

	logEvent("turn_urls_filtered", {
		kept: keptUrls,
		dropped: droppedUrls,
		filterPort53: FILTER_PORT_53
	});

	return out;
}

function buildCloudflareTurnRequestBody(ttl) {
	const normalizedTtl = Number.isFinite(ttl) ? Math.floor(ttl) : CF_TURN_DEFAULT_TTL;
	const boundedTtl = Math.max(CF_TURN_MIN_TTL, Math.min(CF_TURN_MAX_TTL, normalizedTtl));
	return {
		ttl: boundedTtl
	};
}

function requestCloudflareTurnCredentials(ttl) {
	return new Promise((resolve, reject) => {
		if (!CF_TURN_TOKEN_ID || !CF_TURN_API_TOKEN) {
			reject(new Error("Cloudflare TURN credentials are not configured on the server."));
			return;
		}

		const body = JSON.stringify(buildCloudflareTurnRequestBody(ttl));
		const requestOptions = {
			hostname: "rtc.live.cloudflare.com",
			path: `/v1/turn/keys/${encodeURIComponent(CF_TURN_TOKEN_ID)}/credentials/generate-ice-servers`,
			method: "POST",
			headers: {
				Authorization: `Bearer ${CF_TURN_API_TOKEN}`,
				"Content-Type": "application/json",
				"Content-Length": Buffer.byteLength(body)
			}
		};

		const req = https.request(requestOptions, (resp) => {
			let data = "";
			resp.on("data", (chunk) => {
				data += chunk;
			});
			resp.on("end", () => {
				let parsed;
				try {
					parsed = JSON.parse(data || "{}");
				} catch (_error) {
					reject(new Error("Cloudflare TURN API returned non-JSON response."));
					return;
				}

				if (!resp.statusCode || resp.statusCode < 200 || resp.statusCode >= 300) {
					const apiError = String(parsed?.error || parsed?.message || "unknown");
					reject(new Error(`Cloudflare TURN API failed with status ${resp.statusCode}: ${apiError}`));
					return;
				}

				resolve(parsed);
			});
		});

		req.on("error", (error) => {
			reject(new Error(`Cloudflare TURN API network error: ${error.message}`));
		});

		req.write(body);
		req.end();
	});
}

async function getTurnCredentials(ttl) {
	const now = Date.now();
	if (cachedTurnPayload && (now - cachedTurnPayloadAt) < (CF_TURN_CACHE_SECONDS * 1000)) {
		logEvent("turn_credentials_cache_hit", {
			ageSeconds: Math.round((now - cachedTurnPayloadAt) / 1000)
		});
		return cachedTurnPayload;
	}

	logEvent("turn_credentials_cache_miss", { requestedTtl: ttl });

	const startedAt = Date.now();
	const cfResponse = await requestCloudflareTurnCredentials(ttl);
	logEvent("turn_credentials_cloudflare_ok", {
		durationMs: Date.now() - startedAt,
		// Tells us if Cloudflare sent a list (what we expect) or something else.
		iceServersType: Array.isArray(cfResponse.iceServers) ? "array" : typeof cfResponse.iceServers,
		rawServerCount: Array.isArray(cfResponse.iceServers) ? cfResponse.iceServers.length : null
	});

	const iceServers = sanitizeIceServers(cfResponse.iceServers);
	if (iceServers.length === 0) {
		throw new Error("Cloudflare TURN API returned no usable ICE servers.");
	}

	logEvent("turn_credentials_ready", {
		iceServerCount: iceServers.length,
		urls: iceServers.flatMap((server) => server.urls),
		withCredentials: iceServers.filter((server) => server.username && server.credential).length
	});

	const payload = {
		iceServers
	};

	cachedTurnPayload = payload;
	cachedTurnPayloadAt = now;
	return payload;
}

const httpServer = http.createServer(async (req, res) => {
	const method = String(req.method || "GET").toUpperCase();
	const url = new URL(req.url || "/", `http://${req.headers.host || "localhost"}`);

	if (method === "OPTIONS") {
		res.writeHead(204, {
			"Access-Control-Allow-Origin": "*",
			"Access-Control-Allow-Methods": "GET, OPTIONS",
			"Access-Control-Allow-Headers": "Content-Type, Authorization"
		});
		res.end();
		return;
	}

	if (method === "GET" && url.pathname === "/health") {
		writeJson(res, 200, { ok: true, service: "vamps-signaling-server" });
		return;
	}

	if (method === "GET" && url.pathname === "/turn-credentials") {
		const requestedTtl = Number(url.searchParams.get("ttl") || CF_TURN_DEFAULT_TTL);
		const clientIp = String(req.headers["x-forwarded-for"] || req.socket.remoteAddress || "unknown").split(",")[0].trim();
		logEvent("turn_credentials_requested", { clientIp, requestedTtl });
		try {
			const payload = await getTurnCredentials(requestedTtl);
			writeJson(res, 200, payload);
			logEvent("turn_credentials_served", { clientIp, iceServerCount: payload.iceServers.length });
		} catch (error) {
			logEvent("turn_credentials_error", { error: error.message });
			writeJson(res, 500, { error: error.message });
		}
		return;
	}

	writeJson(res, 404, { error: "Not found" });
});

const wss = new WebSocket.Server({ server: httpServer });

let nextClientId = 1;

// roomName -> { hostId: number | null, clients: Set<number> }
const rooms = new Map();

// clientId -> { socket, room, logWindowStart, logCount, connectedAt, lastMessageAt, missedPongs }
const clients = new Map();

const ROOM_CODE_CHARS = "ABCDEFGHJKLMNPQRSTUVWXY23456789";

function logEvent(event, details = {}) {
	const timestamp = new Date().toISOString();
	console.log(`[${timestamp}] [${event}]`, details);
}

function generateRoomCode(length = 4) {
	let code = "";
	for (let i = 0; i < length; i += 1) {
		const idx = Math.floor(Math.random() * ROOM_CODE_CHARS.length);
		code += ROOM_CODE_CHARS[idx];
	}
	return code;
}

function createUniqueRoomCode() {
	let attempts = 0;
	while (attempts < 1000) {
		const code = generateRoomCode();
		if (!rooms.has(code)) {
			return code;
		}
		attempts += 1;
	}

	throw new Error("Failed to create unique room code.");
}

function send(socket, payload) {
	if (socket.readyState === WebSocket.OPEN) {
		socket.send(JSON.stringify(payload));
	}
}

function sendToClient(clientId, payload) {
	const client = clients.get(clientId);
	if (!client) {
		return;
	}
	send(client.socket, payload);
}

function broadcastToRoom(roomName, payload, excludeClientId = null) {
	const room = rooms.get(roomName);
	if (!room) {
		return;
	}

	for (const clientId of room.clients) {
		if (excludeClientId !== null && clientId === excludeClientId) {
			continue;
		}
		sendToClient(clientId, payload);
	}
}

function getOrCreateRoom(roomName) {
	if (!rooms.has(roomName)) {
		rooms.set(roomName, {
			hostId: null,
			clients: new Set(),
			createdAt: Date.now()
		});
	}
	return rooms.get(roomName);
}

// Shuts a room down: tells everyone still in it, takes them out of it, and deletes it.
// The clients' sockets stay open, so they can host or join another room right away.
function closeRoom(roomName, reason) {
	const room = rooms.get(roomName);
	if (!room) {
		return;
	}

	const remainingPeers = Array.from(room.clients);

	for (const clientId of remainingPeers) {
		sendToClient(clientId, {
			type: "room_closed",
			room: roomName,
			reason
		});

		const client = clients.get(clientId);
		if (client) {
			client.room = null;
		}
	}

	rooms.delete(roomName);
	logEvent("room_closed", {
		room: roomName,
		reason,
		ageSeconds: Math.round((Date.now() - room.createdAt) / 1000),
		kickedPeers: remainingPeers.length,
		roomCount: rooms.size
	});
}

function removeClientFromRoom(clientId) {
	const client = clients.get(clientId);
	if (!client || !client.room) {
		return;
	}

	const roomName = client.room;
	const room = rooms.get(roomName);
	if (!room) {
		client.room = null;
		return;
	}

	const wasHost = room.hostId === clientId;
	room.clients.delete(clientId);

	if (wasHost) {
		logEvent("room_host_left", { room: roomName, hostId: clientId });
		room.hostId = null;
	}

	broadcastToRoom(
		roomName,
		{
			type: "peer_left",
			peer_id: clientId
		},
		clientId
	);

	client.room = null;

	logEvent("room_peer_left", {
		room: roomName,
		peerId: clientId,
		remainingPeers: room.clients.size
	});

	// No host means no room: close it so nobody is left stuck in a room that can't be joined.
	// (This also deletes the room if the host was the last one in it.)
	if (wasHost) {
		closeRoom(roomName, "host_left");
		return;
	}

	if (room.clients.size === 0) {
		rooms.delete(roomName);
		logEvent("room_deleted", { room: roomName });
	}
}

function handleCreateRoom(clientId, payload) {
	let roomName = "";

	removeClientFromRoom(clientId);

	if (payload && typeof payload.room === "string" && payload.room.trim() !== "") {
		roomName = payload.room.trim().toUpperCase();
	}

	if (!roomName) {
		roomName = createUniqueRoomCode();
	}

	const room = getOrCreateRoom(roomName);

	if (room.hostId !== null && room.hostId !== clientId) {
		logEvent("room_create_failed", {
			room: roomName,
			requesterPeerId: clientId,
			reason: "host_already_exists"
		});
		sendToClient(clientId, {
			type: "error",
			message: `Room '${roomName}' already has a host.`
		});
		return;
	}

	room.hostId = clientId;
	room.clients.add(clientId);
	clients.get(clientId).room = roomName;

	sendToClient(clientId, {
		type: "room_created",
		room: roomName,
		host_id: clientId,
		peers: []
	});

	logEvent("room_created", {
		room: roomName,
		hostId: clientId,
		roomCount: rooms.size
	});
}

function handleJoinRoom(clientId, payload) {
	const roomName = String(payload.room || "").trim().toUpperCase();

	if (!roomName) {
		logEvent("room_join_failed", {
			requesterPeerId: clientId,
			reason: "missing_room_code"
		});
		sendToClient(clientId, {
			type: "error",
			message: "Room code is required."
		});
		return;
	}

	removeClientFromRoom(clientId);

	const room = rooms.get(roomName);
	if (!room || room.hostId === null) {
		logEvent("room_join_failed", {
			room: roomName,
			requesterPeerId: clientId,
			reason: "room_not_found"
		});
		sendToClient(clientId, {
			type: "error",
			message: `Room '${roomName}' does not exist.`
		});
		return;
	}

	room.clients.add(clientId);
	clients.get(clientId).room = roomName;

	const existingPeers = Array.from(room.clients).filter((id) => id !== clientId);

	sendToClient(clientId, {
		type: "room_joined",
		room: roomName,
		host_id: room.hostId,
		peers: existingPeers
	});

	broadcastToRoom(
		roomName,
		{
			type: "peer_joined",
			peer_id: clientId
		},
		clientId
	);

	logEvent("room_joined", {
		room: roomName,
		peerId: clientId,
		hostId: room.hostId,
		peerCount: room.clients.size
	});
}

function handleCheckRoom(clientId, payload) {
	const roomName = String(payload.room || "").trim().toUpperCase();
	const room = roomName ? rooms.get(roomName) : null;
	const exists = !!room && room.hostId !== null;

	logEvent("room_check", {
		requesterPeerId: clientId,
		room: roomName,
		exists
	});

	sendToClient(clientId, {
		type: "room_check_result",
		room: roomName,
		exists
	});
}

function handleSignal(clientId, payload) {
	const client = clients.get(clientId);
	if (!client || !client.room) {
		logEvent("signal_failed", {
			fromPeerId: clientId,
			reason: "not_in_room"
		});
		sendToClient(clientId, {
			type: "error",
			message: "Join or create a room before sending signaling data."
		});
		return;
	}

	const room = rooms.get(client.room);
	if (!room) {
		logEvent("signal_failed", {
			fromPeerId: clientId,
			reason: "room_missing"
		});
		sendToClient(clientId, {
			type: "error",
			message: "Room is not available."
		});
		return;
	}

	const toPeer = Number(payload.to_peer || 0);

	if (!toPeer || !room.clients.has(toPeer)) {
		logEvent("signal_failed", {
			fromPeerId: clientId,
			toPeerId: toPeer,
			room: client.room,
			reason: "invalid_target"
		});
		sendToClient(clientId, {
			type: "error",
			message: "Target peer is not in your room."
		});
		return;
	}

	sendToClient(toPeer, {
		type: "signal",
		from_peer: clientId,
		data: payload.data || {}
	});

	logEvent("signal_relayed", {
		room: client.room,
		fromPeerId: clientId,
		toPeerId: toPeer,
		signalType: payload?.data?.type || "unknown"
	});
}

const CLIENT_LOG_MAX_PER_MINUTE = 300;
const CLIENT_LOG_MAX_DETAILS_CHARS = 2000;
const SECRET_KEYS = new Set(["username", "credential", "password", "token"]);

// Clients shouldn't send secrets, but strip them anyway so they never end up in the server logs.
function redactSecrets(value) {
	if (Array.isArray(value)) {
		return value.map(redactSecrets);
	}
	if (value && typeof value === "object") {
		const out = {};
		for (const [key, inner] of Object.entries(value)) {
			out[key] = SECRET_KEYS.has(key.toLowerCase()) ? "[redacted]" : redactSecrets(inner);
		}
		return out;
	}
	return value;
}

// Diagnostics sent by the game client (TURN credential fetches, ICE candidates, connection states, ...).
function handleClientLog(clientId, payload) {
	const client = clients.get(clientId);
	if (!client) {
		return;
	}

	const now = Date.now();
	if (now - client.logWindowStart > 60000) {
		client.logWindowStart = now;
		client.logCount = 0;
	}
	client.logCount += 1;

	if (client.logCount > CLIENT_LOG_MAX_PER_MINUTE) {
		if (client.logCount === CLIENT_LOG_MAX_PER_MINUTE + 1) {
			logEvent("client_log_rate_limited", { peerId: clientId });
		}
		return;
	}

	const event = String(payload.event || "unknown").slice(0, 64);
	let details = JSON.stringify(redactSecrets(payload.details ?? {}));
	if (details.length > CLIENT_LOG_MAX_DETAILS_CHARS) {
		details = `${details.slice(0, CLIENT_LOG_MAX_DETAILS_CHARS)}...(truncated)`;
	}

	logEvent("client_log", {
		peerId: clientId,
		room: client.room,
		event,
		details
	});
}

function handleMessage(clientId, rawData) {
	let payload;
	try {
		payload = JSON.parse(rawData.toString());
	} catch (_error) {
		logEvent("invalid_payload", { peerId: clientId });
		sendToClient(clientId, {
			type: "error",
			message: "Invalid JSON payload."
		});
		return;
	}

	const messageType = payload.type;

	switch (messageType) {
		case "create_room":
			handleCreateRoom(clientId, payload);
			break;
		case "check_room":
			handleCheckRoom(clientId, payload);
			break;
		case "join_room":
			handleJoinRoom(clientId, payload);
			break;
		case "signal":
			handleSignal(clientId, payload);
			break;
		case "log":
			handleClientLog(clientId, payload);
			break;
		case "keepalive":
			// Only exists to keep the connection from going idle; receiving it already reset the heartbeat counter.
			break;
		default:
			logEvent("unknown_message_type", {
				peerId: clientId,
				messageType: String(messageType)
			});
			sendToClient(clientId, {
				type: "error",
				message: `Unknown message type: ${String(messageType)}`
			});
			break;
	}
}

wss.on("connection", (socket) => {
	const clientId = nextClientId;
	nextClientId += 1;

	clients.set(clientId, {
		socket,
		room: null,
		logWindowStart: Date.now(),
		logCount: 0,
		connectedAt: Date.now(),
		lastMessageAt: Date.now(),
		missedPongs: 0
	});

	send(socket, {
		type: "welcome",
		peer_id: clientId
	});

	logEvent("peer_connected", {
		peerId: clientId,
		connectedPeers: clients.size
	});

	socket.on("message", (data) => {
		const client = clients.get(clientId);
		if (client) {
			client.lastMessageAt = Date.now();
			// Any message proves the connection is alive, even if a pong got delayed.
			client.missedPongs = 0;
		}
		handleMessage(clientId, data);
	});

	socket.on("pong", () => {
		const client = clients.get(clientId);
		if (client) {
			client.missedPongs = 0;
		}
	});

	socket.on("close", (code, reasonBuffer) => {
		const client = clients.get(clientId);

		// Why did this connection end? This is the first thing to look at when a room closes unexpectedly.
		//   1000 = the client closed it on purpose      1001 = going away (page/app closing, or a proxy)
		//   1005 = closed with no status                 1006 = dropped with no goodbye (network, proxy, sleep, crash)
		if (client) {
			const roomName = client.room;
			const room = roomName ? rooms.get(roomName) : null;
			logEvent("peer_socket_closed", {
				peerId: clientId,
				code,
				reason: reasonBuffer ? reasonBuffer.toString() : "",
				room: roomName,
				wasHost: !!room && room.hostId === clientId,
				connectedSeconds: Math.round((Date.now() - client.connectedAt) / 1000),
				secondsSinceLastMessage: Math.round((Date.now() - client.lastMessageAt) / 1000)
			});
		}

		removeClientFromRoom(clientId);
		clients.delete(clientId);
		logEvent("peer_disconnected", {
			peerId: clientId,
			connectedPeers: clients.size
		});
	});

	socket.on("error", (error) => {
		removeClientFromRoom(clientId);
		clients.delete(clientId);
		logEvent("peer_socket_error", {
			peerId: clientId,
			error: error?.message || "unknown"
		});
	});
});

setInterval(() => {
	for (const [clientId, client] of clients) {
		// A client that never answers our pings is gone (sleeping computer, dead network, paused debugger).
		if (client.missedPongs >= HEARTBEAT_MAX_MISSED) {
			logEvent("peer_heartbeat_timeout", {
				peerId: clientId,
				room: client.room,
				missedPongs: client.missedPongs,
				secondsSinceLastMessage: Math.round((Date.now() - client.lastMessageAt) / 1000)
			});
			client.socket.terminate();
			continue;
		}

		client.missedPongs += 1;
		if (client.socket.readyState === WebSocket.OPEN) {
			client.socket.ping();
		}
	}
}, HEARTBEAT_INTERVAL_MS);

httpServer.listen(PORT, HOST, () => {
	logEvent("server_started", {
		host: HOST,
		port: PORT,
		turnConfigured: Boolean(CF_TURN_TOKEN_ID && CF_TURN_API_TOKEN),
		heartbeatSeconds: HEARTBEAT_INTERVAL_MS / 1000,
		heartbeatMaxMissed: HEARTBEAT_MAX_MISSED
	});
});