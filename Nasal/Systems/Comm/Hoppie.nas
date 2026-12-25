# A3XX CPDLC / telex over the Hoppie ACARS network (custom)
# Logic modelled on the FlyByWire A32NX ATSU:
#  - NOTIFICATION (logon) to an ATC station, CONNECTION STATUS, DISCONNECT (logoff)
#  - uplinks shown on the DCDU with WILCO/UNABLE/STBY, AFFIRM/NEGATIVE, ROGER, then SEND
#  - downlink requests built on the MCDU ATC pages, shown on the DCDU, then SEND
#  - DEPART REQ (pre-departure clearance) sent as telex
# Hoppie protocol: https://www.hoppie.nl/acars/tech/
#   /data2/<msg nbr>/<reply-to nbr>/<response attribute>/<text>
# The personal Hoppie logon code is entered in the menu "A320 > Hoppie ACARS (CPDLC)" and kept in
# <FG_HOME>/Export/A320-family-config.xml (acconfig options), never written into the aircraft files.

var hoppieUrl = "https://www.hoppie.nl/acars/system/connect.html";

var hoppieLogonNode = props.globals.initNode("/network/hoppie/logon-code", "", "STRING");
var hoppieStatusNode = props.globals.initNode("/network/hoppie/status", "", "STRING");
var hoppieLastPollNode = props.globals.initNode("/network/hoppie/last-poll", "", "STRING");
var hoppieDebugNode = props.globals.initNode("/network/hoppie/debug", 0, "BOOL");
var cpdlcLinkStatus = props.globals.initNode("/network/cpdlc/link/status", 0, "INT"); # 0 none, 1 notified, 2 connected
var cpdlcAuthority = props.globals.initNode("/network/cpdlc/link/data-authority", "", "STRING");
var cpdlcNextAuthority = props.globals.initNode("/network/cpdlc/link/next-data-authority", "", "STRING");
var cpdlcLight = props.globals.initNode("/network/cpdlc/new-message-light", 0, "BOOL");
var cpdlcRing = props.globals.initNode("/network/cpdlc/new-message-ringtone", 0, "BOOL");

var hoppieLog = func(s) {
	if (hoppieDebugNode.getBoolValue()) {
		logprint(LOG_ALERT, "Hoppie: " ~ s);
	}
};

var utcHHMM = func() {
	var t = getprop("/sim/time/gmt-string"); # hh:mm:ss
	if (t == nil or size(t) < 5) return "0000";
	return substr(t, 0, 2) ~ substr(t, 3, 2);
};

var urlEncode = func(s) {
	var out = "";
	for (var k = 0; k < size(s); k += 1) {
		var c = s[k];
		if ((c >= 48 and c <= 57) or (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or c == 45 or c == 46 or c == 95 or c == 126) {
			out ~= chr(c);
		} else {
			out ~= sprintf("%%%02X", c);
		}
	}
	return out;
};

# word wrap for the DCDU (28 characters), "\n" forces a new line
var wrapText = func(text, width = 28) {
	var lines = [];
	foreach (var para; split("\n", text)) {
		var line = "";
		foreach (var w; split(" ", para)) {
			if (w == "") continue;
			while (size(w) > width) { # very long words
				if (line != "") { append(lines, line); line = ""; }
				append(lines, substr(w, 0, width));
				w = substr(w, width);
			}
			if (line == "") {
				line = w;
			} elsif (size(line) + 1 + size(w) <= width) {
				line ~= " " ~ w;
			} else {
				append(lines, line);
				line = w;
			}
		}
		append(lines, line);
	}
	while (size(lines) > 1 and lines[-1] == "") pop(lines);
	return lines;
};

var Hoppie = {
	pollTimer: nil,
	busy: 0,
	online: 0,
	callsign: func() {
		if (!fmgc.FMGCInternal.flightNumSet) return "";
		return string.uc(string.trim(fmgc.FMGCInternal.flightNum));
	},
	logonCode: func() {
		return string.trim(hoppieLogonNode.getValue() or "");
	},
	available: func() {
		return me.logonCode() != "" and me.callsign() != "" and ATSU.working;
	},
	# send one request to the Hoppie server; onOk(responseText) on "ok ..." answer
	request: func(to, type, packet, onOk = nil, onFail = nil) {
		if (me.logonCode() == "") {
			hoppieStatusNode.setValue("NO LOGON CODE");
			if (onFail != nil) onFail("NO LOGON CODE");
			return 0;
		}
		var from = me.callsign();
		if (from == "") from = "NOCALL"; # only for the connection test
		var url = hoppieUrl ~ "?logon=" ~ urlEncode(me.logonCode()) ~ "&from=" ~ urlEncode(from) ~ "&to=" ~ urlEncode(to) ~ "&type=" ~ type ~ "&packet=" ~ urlEncode(packet);
		hoppieLog("-> " ~ type ~ " to " ~ to ~ ": " ~ packet);
		var self = me;
		http.load(url).done(func(r) {
			var resp = string.trim(r.response or "");
			hoppieLog("<- " ~ resp);
			if (left(resp, 2) == "ok") {
				self.online = 1;
				hoppieStatusNode.setValue("ONLINE");
				if (onOk != nil) onOk(resp);
			} else {
				self.online = 0;
				if (left(resp, 7) == "error {" and right(resp, 1) == "}") resp = substr(resp, 7, size(resp) - 8);
				resp = (resp == "") ? "NO ANSWER" : string.uc(resp);
				hoppieStatusNode.setValue(resp);
				if (onFail != nil) onFail(resp);
			}
		}).fail(func(r) {
			self.online = 0;
			hoppieStatusNode.setValue("NETWORK ERROR");
			hoppieLog("request failed");
			if (onFail != nil) onFail("NETWORK ERROR");
		});
		return 1;
	},
	# split "ok {FROM type {packet}} {FROM type {packet}}" into [{from, type, packet}]
	parseMessages: func(resp) {
		var msgs = [];
		var depth = 0;
		var start = -1;
		for (var k = 0; k < size(resp); k += 1) {
			var c = resp[k];
			if (c == 123) { # {
				depth += 1;
				if (depth == 1) start = k + 1;
			} elsif (c == 125) { # }
				if (depth == 1 and start >= 0) {
					var body = substr(resp, start, k - start);
					var p1 = find(" ", body);
					var p2 = (p1 >= 0) ? find(" ", substr(body, p1 + 1)) : -1;
					var b1 = find("{", body);
					var b2 = -1;
					for (var j = size(body) - 1; j >= 0; j -= 1) {
						if (body[j] == 125) { b2 = j; break; }
					}
					if (p1 > 0 and b1 > p1 and b2 > b1) {
						append(msgs, {
							from: string.uc(substr(body, 0, p1)),
							type: string.lc(string.trim(substr(body, p1 + 1, b1 - p1 - 1))),
							packet: substr(body, b1 + 1, b2 - b1 - 1),
						});
					}
				}
				depth -= 1;
				if (depth < 0) depth = 0;
			}
		}
		return msgs;
	},
	poll: func() {
		if (!me.available() or me.busy) return;
		me.busy = 1;
		var self = me;
		me.request("SERVER", "poll", "", func(resp) {
			self.busy = 0;
			hoppieLastPollNode.setValue(utcHHMM() ~ "Z");
			foreach (var m; self.parseMessages(resp)) {
				call(func CPDLC.receive(m.from, m.type, m.packet), nil, nil, nil, var err = []);
				if (size(err)) logprint(LOG_ALERT, "Hoppie: error handling message: " ~ err[0]);
			}
		}, func(resp) {
			self.busy = 0;
		});
	},
	# Hoppie asks for a random poll interval of 45..75 s
	schedule: func() {
		if (me.pollTimer == nil) {
			me.pollTimer = maketimer(60, func {
				me.poll();
				me.pollTimer.restart(45 + rand() * 30);
			});
			me.pollTimer.singleShot = 0;
		}
		if (!me.pollTimer.isRunning) me.pollTimer.start();
	},
	# Hoppie allows polling every 20 s for a short time when an answer is expected:
	# after a logon / request / response, poll every 20 s for 2 minutes, then back to 45..75 s
	fastUntil: 0,
	fastTimer: nil,
	pollSoon: func(delay = 20) {
		me.fastUntil = pts.Sim.Time.elapsedSec.getValue() + 120;
		if (me.fastTimer == nil) {
			me.fastTimer = maketimer(20, func {
				if (pts.Sim.Time.elapsedSec.getValue() > me.fastUntil) {
					me.fastTimer.stop();
					return;
				}
				me.poll();
				if (me.pollTimer != nil) me.pollTimer.restart(45 + rand() * 30); # no normal poll right after a fast one
			});
		}
		if (!me.fastTimer.isRunning) me.fastTimer.start();
	},
};

# ----------------------------------------------------------------------------------------------------
# CPDLC
# ----------------------------------------------------------------------------------------------------
var CpdlcMessage = {
	new: func(dir, station, text, ra = "N", id = 0, mrn = "", kind = "cpdlc") {
		var m = {parents: [CpdlcMessage]};
		m.dir = dir;          # "UP" (from ATC) or "DOWN" (to ATC)
		m.station = station;
		m.text = text;
		m.ra = ra;            # WU, AN, R, Y, N, NE
		m.id = id;            # message number (theirs for UP, ours for DOWN)
		m.mrn = mrn;          # message this one answers
		m.kind = kind;        # "cpdlc" or "telex"
		m.time = utcHHMM() ~ "Z";
		m.status = (dir == "DOWN") ? "DRAFT" : "OPEN"; # OPEN, STBY, SENDING, SENT, RESPONDED, CLOSED, FAILED
		m.selected = nil;     # response chosen on the DCDU, not sent yet
		m.response = nil;     # response sent
		m.page = 0;
		m.lines = wrapText(text);
		m.answer = nil;       # for downlinks: text of the ATC answer
		m.sendFailed = 0;
		return m;
	},
	needsResponse: func() {
		return me.dir == "UP" and me.kind == "cpdlc" and (me.ra == "WU" or me.ra == "AN" or me.ra == "R" or me.ra == "Y");
	},
};

var responseTexts = {WILCO: "WILCO", UNABLE: "UNABLE", STBY: "STANDBY", AFFIRM: "AFFIRM", NEGATIVE: "NEGATIVE", ROGER: "ROGER"};

var CPDLC = {
	min: 0,             # our message counter
	station: "",        # station we are connected / logging on to
	logonMin: -1,
	record: [],         # all messages (MSG RECORD), newest last
	dcdu: [],           # messages currently on the DCDU
	current: 0,
	alert: 0,
	flashTimer: nil,
	ringTimer: nil,
	nextMin: func() {
		me.min += 1;
		if (me.min > 63) me.min = 1;
		return me.min;
	},
	status: func() { return cpdlcLinkStatus.getValue(); },
	setLink: func(status, station) {
		cpdlcLinkStatus.setValue(status);
		cpdlcAuthority.setValue(station);
		notificationSystem.notifyAirport = (station == "") ? notificationSystem.notifyAirport : station;
		notificationSystem.hasNotified = (status >= 1);
		me.refresh();
	},
	refresh: func() {
		if (canvas_dcdu.DCDU != nil) canvas_dcdu.DCDU.refresh();
		for (var i = 0; i < 2; i += 1) {
			if (canvas_mcdu.pageSwitch[i] != nil) canvas_mcdu.pageSwitch[i].setBoolValue(0);
		}
	},
	# --- logon / logoff -------------------------------------------------------------------------
	# returns an error text for the MCDU or nil
	logon: func(station) {
		if (Hoppie.logonCode() == "") return "NO HOPPIE LOGON CODE";
		if (Hoppie.callsign() == "") return "NO FLT NBR";
		if (!ATSU.working) return "NOT ALLOWED";
		if (me.status() == 2 and me.station != station) {
			me.logoff(); # only one active ATC
		}
		me.station = station;
		me.logonMin = me.nextMin();
		me.setLink(1, station);
		Hoppie.schedule();
		var self = me;
		Hoppie.request(station, "cpdlc", "/data2/" ~ me.logonMin ~ "//Y/REQUEST LOGON", func(r) {
			self.addRecord(CpdlcMessage.new("DOWN", station, "REQUEST LOGON", "Y", self.logonMin)).status = "SENT";
			Hoppie.pollSoon();
		}, func(r) {
			self.setLink(0, "");
			self.showSystemMessage("NOTIFICATION FAILED: " ~ string.uc(r));
		});
		return nil;
	},
	logoff: func() {
		if (me.station != "" and me.status() >= 1) {
			Hoppie.request(me.station, "cpdlc", "/data2/" ~ me.nextMin() ~ "//N/LOGOFF");
		}
		me.station = "";
		me.logonMin = -1;
		cpdlcNextAuthority.setValue("");
		me.setLink(0, "");
	},
	# --- receiving ------------------------------------------------------------------------------
	receive: func(from, type, packet) {
		if (type == "cpdlc") {
			me.receiveCpdlc(from, packet);
		} elsif (type == "telex") {
			var m = CpdlcMessage.new("UP", from, me.cleanText(packet), "N", 0, "", "telex");
			me.addRecord(m);
			me.toDcdu(m, 1);
			autoPrintUplink("TELEX " ~ m.time ~ " FROM " ~ from, m.text); # (custom) printer
		} # progress, position, ads-c, ping: ignored
	},
	cleanText: func(t) {
		t = string.replace(t, "@_@", "\n");
		t = string.replace(t, "@", "");
		return string.uc(string.trim(t));
	},
	receiveCpdlc: func(from, packet) {
		if (left(packet, 7) != "/data2/") return;
		var rest = substr(packet, 7);
		var f = [];
		for (var k = 0; k < 3; k += 1) {
			var p = find("/", rest);
			if (p < 0) return;
			append(f, substr(rest, 0, p));
			rest = substr(rest, p + 1);
		}
		var id = num(f[0]) or 0;
		var mrn = f[1];
		var ra = string.uc(f[2]);
		var text = me.cleanText(rest);
		var mrnNum = num(mrn);

		# connection management
		if (find("LOGON ACCEPTED", text) == 0 or (mrnNum != nil and mrnNum == me.logonMin and me.status() == 1 and find("UNABLE", text) != 0)) {
			me.station = from;
			me.setLink(2, from);
			me.addRecord(CpdlcMessage.new("UP", from, text, "NE", id, mrn)).status = "CLOSED";
			return;
		}
		if (text == "LOGOFF" or find("SERVICE TERMINATED", text) == 0) {
			me.addRecord(CpdlcMessage.new("UP", from, text, "N", id, mrn)).status = "CLOSED";
			if (from == me.station) {
				var next = cpdlcNextAuthority.getValue();
				me.station = "";
				me.setLink(0, "");
				if (next != "" and next != from) {
					me.logon(next); # automatic transfer to the next ATC
				}
			}
			return;
		}
		if (find("HANDOVER", text) == 0) { # TopSky: "HANDOVER @EDWW" -> log on to the next unit
			var parts = split(" ", text);
			var next = string.trim(parts[-1]);
			me.addRecord(CpdlcMessage.new("UP", from, text, "N", id, mrn)).status = "CLOSED";
			if (next != "" and next != from) {
				cpdlcNextAuthority.setValue(next);
				me.logon(next);
			}
			return;
		}
		if (find("NEXT DATA AUTHORITY", text) == 0) {
			var parts = split(" ", text);
			cpdlcNextAuthority.setValue(string.trim(parts[-1]));
		}
		if (find("CURRENT ATC UNIT", text) == 0) {
			if (me.status() == 1) me.setLink(2, from);
			me.addRecord(CpdlcMessage.new("UP", from, text, "N", id, mrn)).status = "CLOSED";
			return;
		}
		if (mrnNum != nil and mrnNum == me.logonMin and me.status() == 1 and find("UNABLE", text) == 0) {
			me.setLink(0, "");
		}

		var m = CpdlcMessage.new("UP", from, text, ra, id, mrn);
		if (ra == "NE") m.ra = "N";
		# answer to one of our requests?
		if (mrnNum != nil) {
			foreach (var d; me.record) {
				if (d.dir == "DOWN" and d.id == mrnNum and d.station == from) {
					d.answer = text;
					d.status = "RESPONDED";
				}
			}
		}
		me.addRecord(m);
		me.toDcdu(m, 1);
	},
	# --- sending --------------------------------------------------------------------------------
	# draft a downlink from the MCDU; it goes to the DCDU and is sent with SEND
	draft: func(text, ra = "Y", kind = "cpdlc", to = nil) {
		if (to == nil) to = me.station;
		var m = CpdlcMessage.new("DOWN", to, text, ra, 0, "", kind);
		me.toDcdu(m, 0);
		return m;
	},
	sendDraft: func(m) {
		if (m.kind == "cpdlc" and (me.status() != 2 or m.station == "")) {
			m.status = "FAILED";
			m.statusText = "NO ACTIVE ATC";
			me.refresh();
			return;
		}
		m.id = me.nextMin();
		m.status = "SENDING";
		me.addRecord(m);
		var packet = (m.kind == "cpdlc") ? ("/data2/" ~ m.id ~ "//" ~ m.ra ~ "/" ~ m.text) : m.text;
		var self = me;
		Hoppie.request(m.station, m.kind, packet, func(r) {
			m.status = "SENT";
			m.time = utcHHMM() ~ "Z";
			self.refresh();
			Hoppie.pollSoon();
		}, func(r) {
			m.status = "FAILED";
			self.refresh();
		});
		me.refresh();
	},
	sendResponse: func(m) {
		if (m.selected == nil) return;
		var key = m.selected;
		var self = me;
		var before = m.status;
		m.sendFailed = 0;
		m.status = "SENDING";
		var packet = "/data2/" ~ me.nextMin() ~ "/" ~ m.id ~ "/N/" ~ responseTexts[key];
		Hoppie.request(m.station, "cpdlc", packet, func(r) {
			if (key == "STBY") {
				m.status = "STBY";
			} else {
				m.status = "RESPONDED";
				m.response = key;
			}
			m.selected = nil;
			self.addRecord(CpdlcMessage.new("DOWN", m.station, responseTexts[key], "N", self.min, m.id)).status = "SENT";
			self.stopAlertIfDone();
			self.refresh();
		}, func(r) {
			m.status = before; # answer again (retry)
			m.sendFailed = 1;
			self.refresh();
		});
		me.refresh();
	},
	# --- DCDU queue -----------------------------------------------------------------------------
	addRecord: func(m) {
		foreach (var r; me.record) {
			if (r == m) return m;
		}
		append(me.record, m);
		if (size(me.record) > 50) me.record = subvec(me.record, size(me.record) - 50);
		return m;
	},
	toDcdu: func(m, alert) {
		append(me.dcdu, m);
		if (size(me.dcdu) == 1 or !alert) {
			me.current = size(me.dcdu) - 1;
		}
		if (alert) me.startAlert();
		me.refresh();
	},
	currentMsg: func() {
		if (size(me.dcdu) == 0) return nil;
		if (me.current >= size(me.dcdu)) me.current = size(me.dcdu) - 1;
		if (me.current < 0) me.current = 0;
		return me.dcdu[me.current];
	},
	closeCurrent: func() {
		var m = me.currentMsg();
		if (m == nil) return;
		if (m.needsResponse() and (m.status == "OPEN" or m.status == "STBY")) return; # must be answered first
		if (m.dir == "UP" and m.status != "RESPONDED") m.status = "CLOSED";
		var n = [];
		forindex (var k; me.dcdu) {
			if (k != me.current) append(n, me.dcdu[k]);
		}
		me.dcdu = n;
		me.stopAlertIfDone();
		me.refresh();
	},
	msgStep: func(d) {
		if (size(me.dcdu) == 0) return;
		me.current = math.mod(me.current + d + size(me.dcdu), size(me.dcdu));
		me.refresh();
	},
	pageStep: func(d) {
		var m = me.currentMsg();
		if (m == nil) return;
		var pages = math.floor((size(m.lines) + 3) / 4);
		m.page = math.min(math.max(m.page + d, 0), math.max(pages - 1, 0));
		me.refresh();
	},
	showSystemMessage: func(text) {
		var m = CpdlcMessage.new("UP", "ATSU", text, "N", 0, "", "system");
		me.toDcdu(m, 0);
	},
	# --- ATC MSG pushbutton / ring --------------------------------------------------------------
	startAlert: func() {
		me.alert = 1;
		cpdlcRing.setBoolValue(1);
		cpdlcLight.setBoolValue(1);
		if (me.flashTimer == nil) {
			me.flashTimer = maketimer(0.5, func {
				if (!me.alert) {
					cpdlcLight.setBoolValue(0);
					me.flashTimer.stop();
					return;
				}
				cpdlcLight.setBoolValue(!cpdlcLight.getBoolValue());
			});
			me.ringTimer = maketimer(15, func {
				if (!me.alert) {
					me.ringTimer.stop();
					return;
				}
				cpdlcRing.setBoolValue(0);
				settimer(func { if (me.alert) cpdlcRing.setBoolValue(1); }, 0.2);
			});
		}
		me.flashTimer.start();
		me.ringTimer.start();
		settimer(func cpdlcRing.setBoolValue(0), 3);
	},
	ackAlert: func() {
		me.alert = 0;
		cpdlcLight.setBoolValue(0);
		cpdlcRing.setBoolValue(0);
	},
	stopAlertIfDone: func() {
		foreach (var m; me.dcdu) {
			if (m.dir == "UP" and (m.status == "OPEN")) return;
		}
		me.ackAlert();
	},
};

# Power loss: link lost
setlistener("/systems/electrical/bus/dc-1", func(n) {
	if (n.getValue() < 25 and getprop("/systems/electrical/bus/ac-1") < 110 and CPDLC.status() != 0) {
		CPDLC.station = "";
		CPDLC.setLink(0, "");
	}
}, 0, 0);

# start polling once a logon code and a flight number exist (incoming PDC/telex also without logon)
var hoppieStartTimer = maketimer(10, func {
	if (Hoppie.available()) Hoppie.schedule();
});
setlistener("/sim/signals/fdm-initialized", func {
	hoppieStartTimer.start();
}, 0, 0);
