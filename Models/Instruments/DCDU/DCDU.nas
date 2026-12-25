# A3XX DCDU

# Copyright (c) 2026 Josh Davidson (Octal450)

var DCDU = nil;
var DCDU_test = nil;
var DCDU_display = nil;
var et = 0;
var acconfig = props.globals.getNode("/systems/acconfig/autoconfig-running", 1);

# props.nas nodes
var dcdu_rate = props.globals.getNode("/systems/acconfig/options/dcdu-rate", 1);

var dcdu_test = props.globals.initNode("/instrumentation/du/dcdu-test", 0, "BOOL");
var dcdu_test_time = props.globals.initNode("/instrumentation/du/dcdu-test-time", 0.0, "DOUBLE");
var dcdu_offtime = props.globals.initNode("/instrumentation/du/dcdu-off-time", 0.0, "DOUBLE");
var dcdu_test_amount = props.globals.initNode("/instrumentation/du/dcdu-test-amount", 0.0, "DOUBLE");

# todo 16.5 watts

var canvas_DCDU_base = {
	init: func(canvas_group, file) {
		var font_mapper = func(family, weight) {
			return "LiberationMonoCustom.ttf";
		};
		
		canvas.parsesvg(canvas_group, file, {"font-mapper": font_mapper});
		
		var svg_keys = me.getKeys();
		foreach(var key; svg_keys) {
			me[key] = canvas_group.getElementById(key);
			var svg_keys = me.getKeys();

			foreach (var key; svg_keys) {
				me[key] = canvas_group.getElementById(key);

				var clip_el = canvas_group.getElementById(key ~ "_clip");
				if (clip_el != nil) {
					clip_el.setVisible(0);
					var tran_rect = clip_el.getTransformedBounds();

					var clip_rect = sprintf("rect(%d,%d, %d,%d)", 
					tran_rect[1], # 0 ys
					tran_rect[2], # 1 xe
					tran_rect[3], # 2 ye
					tran_rect[0]); #3 xs
					#   coordinates are top,right,bottom,left (ys, xe, ye, xs) ref: l621 of simgear/canvas/CanvasElement.cxx
					me[key].set("clip", clip_rect);
					me[key].set("clip-frame", canvas.Element.PARENT);
				}
			}
		}
		me.page = canvas_group;
		
		return me;
	},
	getKeys: func() {
		return [];
	},
	updateTest: func() {
		if (systems.ELEC.Bus.dc1.getValue() >= 25 or systems.ELEC.Bus.ac1.getValue() >= 110) {
			if (dcdu_offtime.getValue() + 3 < et) { 
				if (pts.Gear.wow[0].getValue() == 1) {
					if (acconfig.getValue() != 1 and dcdu_test.getValue() != 1) {
						dcdu_test.setValue(1);
						dcdu_test_amount.setValue(math.round((rand() * 5 ) + 25, 0.1));
						dcdu_test_time.setValue(et);
					} else if (acconfig.getValue() == 1 and dcdu_test.getValue() != 1) {
						dcdu_test.setValue(1);
						dcdu_test_amount.setValue(math.round((rand() * 5 ) + 25, 0.1));
						dcdu_test_time.setValue(et - 20);
					}
				} else {
					dcdu_test.setValue(1);
					dcdu_test_amount.setValue(0);
					dcdu_test_time.setValue(-100);
				}
			}
		} else {
			dcdu_test.setValue(0);
			dcdu_offtime.setValue(et);
		}
	},
	update: func() {
		et = pts.Sim.Time.elapsedSec.getValue();
		if (systems.ELEC.Bus.dc1.getValue() >= 25 or systems.ELEC.Bus.ac1.getValue() >= 110) {
			pts.Instrumentation.Dcdu.lcdOn.setBoolValue(1);
			if (dcdu_test_time.getValue() + dcdu_test_amount.getValue() >= et) {
				DCDU.page.hide();
				DCDU_test.page.show();
			} else {
				DCDU.page.show();
				DCDU_test.page.hide();
				DCDU.update();
			}
		} else {
			DCDU.page.hide();
			DCDU_test.page.hide();
			pts.Instrumentation.Dcdu.lcdOn.setBoolValue(0);
		}
	},
};

var CPDLCstatusNode = props.globals.getNode("/network/cpdlc/link/status", 1);
var CPDLCauthority = props.globals.getNode("/network/cpdlc/link/data-authority", 1);

var canvas_DCDU = {
	showingMessage: 0,
	new: func(canvas_group, file) {
		var m = {parents: [canvas_DCDU, canvas_DCDU_base]};
		m.init(canvas_group, file);
		m.hideResponses();
		m.refresh();
		return m;
	},
	getKeys: func() {
		return ["Line1","Line2","Line3","Line4","MessageTimeStamp","ADSConnection","RecallMode","LinkLost","Recall","Close","STBY","WILCO",
		"UNABLE","OTHER"];
	},
	cache: {
		adsCount: 0,
		adsState: 0,
	},
	currentMessage: nil,
	update: func() {
		me["LinkLost"].hide();
		me["Recall"].hide();
		if (!me.showingMessage) {
			if (atsu.ADS.state == 2) {
				me["ADSConnection"].setText("ADS CONNECTED(" ~ atsu.ADS.getCount() ~ ")");
				me["ADSConnection"].show();
			} else {
				me["ADSConnection"].hide();
			}
		} else {
			me["ADSConnection"].hide();
		}
	},
	hideResponses: func() {
		me["Close"].hide();
		me["WILCO"].hide();
		me["STBY"].hide();
		me["UNABLE"].hide();
		me["OTHER"].hide();
		me["RecallMode"].hide();
	},
	# (custom) Hoppie CPDLC display: L1 = left upper, L2 = left lower, R1 = right upper, R2 = right lower
	opts: {L1: nil, L2: nil, R1: nil, R2: nil},
	setOpt: func(key, elem, label) {
		me.opts[key] = label;
		if (label == nil) {
			me[elem].hide();
		} else {
			var isLeft = (key == "L1" or key == "L2");
			me[elem].setText(isLeft ? ("*" ~ label) : (label ~ "*"));
			me[elem].show();
		}
	},
	setStatus: func(text) {
		if (text == nil or text == "") {
			me["RecallMode"].hide();
		} else {
			me["RecallMode"].setText(text);
			me["RecallMode"].show();
		}
	},
	refresh: func() {
		var m = atsu.CPDLC.currentMsg();
		me.hideResponses();
		me["Close"].hide();
		me.opts = {L1: nil, L2: nil, R1: nil, R2: nil};
		if (m == nil) {
			me.showingMessage = 0;
			me.currentMessage = nil;
			me["MessageTimeStamp"].hide();
			me.updateActiveATC();
			return;
		}
		me.showingMessage = 1;
		me.currentMessage = m;
		var n = size(atsu.CPDLC.dcdu);
		var head = m.time ~ (m.dir == "UP" ? " FROM " : " TO ") ~ (m.kind == "system" ? "ATSU" : m.station ~ (m.kind == "telex" ? "" : " CTL"));
		if (n > 1) head ~= "   MSG " ~ (atsu.CPDLC.current + 1) ~ "/" ~ n;
		me["MessageTimeStamp"].setText(head);
		me["MessageTimeStamp"].show();
		var pages = math.max(math.floor((size(m.lines) + 3) / 4), 1);
		for (var k = 0; k < 4; k += 1) {
			var idx = m.page * 4 + k;
			if (idx < size(m.lines)) {
				me["Line" ~ (k + 1)].setText(m.lines[idx]);
				me["Line" ~ (k + 1)].show();
			} else {
				me["Line" ~ (k + 1)].hide();
			}
		}
		var status = "";
		if (pages > 1) status = "PGE " ~ (m.page + 1) ~ "/" ~ pages ~ "  ";
		if (m.dir == "UP") {
			if (m.status == "SENDING") {
				status ~= "SENDING";
			} elsif (m.status == "FAILED") {
				status ~= "SEND FAILED";
				me.setOpt("R2", "WILCO", "CLOSE");
			} elsif (m.status == "RESPONDED") {
				status ~= m.response ~ " SENT";
				me.setOpt("R2", "WILCO", "CLOSE");
			} elsif (m.selected != nil) {
				status ~= (m.sendFailed ? "SEND FAILED " : "") ~ m.selected;
				me.setOpt("L1", "UNABLE", "CANCEL");
				me.setOpt("R2", "WILCO", "SEND");
			} elsif (m.needsResponse() and (m.status == "OPEN" or m.status == "STBY")) {
				if (m.status == "STBY") status ~= "STBY SENT";
				if (m.ra == "WU") {
					me.setOpt("L1", "UNABLE", "UNABLE");
					me.setOpt("R2", "WILCO", "WILCO");
				} elsif (m.ra == "AN") {
					me.setOpt("L1", "UNABLE", "NEGATIVE");
					me.setOpt("R2", "WILCO", "AFFIRM");
				} else {
					me.setOpt("L1", "UNABLE", "UNABLE");
					me.setOpt("R2", "WILCO", "ROGER");
				}
				if (m.status != "STBY") me.setOpt("R1", "STBY", "STBY");
			} else {
				me.setOpt("R2", "WILCO", "CLOSE");
			}
		} else {
			if (m.status == "DRAFT") {
				status ~= "DRAFT";
				me.setOpt("L1", "UNABLE", "CANCEL");
				me.setOpt("R2", "WILCO", "SEND");
			} elsif (m.status == "SENDING") {
				status ~= "SENDING";
			} elsif (m.status == "FAILED") {
				status ~= (atsu.CPDLC.status() != 2 and m.kind == "cpdlc") ? "NO ACTIVE ATC" : "SEND FAILED";
				me.setOpt("L1", "UNABLE", "CANCEL");
				me.setOpt("R2", "WILCO", "SEND");
			} else {
				status ~= (m.answer != nil) ? "ANSWERED" : "SENT";
				me.setOpt("R2", "WILCO", "CLOSE");
			}
		}
		me.setStatus(status);
	},
	press: func(key) {
		var m = atsu.CPDLC.currentMsg();
		var label = me.opts[key];
		if (m == nil or label == nil) return;
		if (label == "CLOSE") {
			atsu.CPDLC.closeCurrent();
		} elsif (label == "SEND") {
			if (m.dir == "UP") {
				atsu.CPDLC.sendResponse(m);
			} else {
				atsu.CPDLC.sendDraft(m);
			}
		} elsif (label == "CANCEL") {
			if (m.dir == "UP") {
				m.selected = nil;
				me.refresh();
			} else {
				m.status = "CLOSED";
				atsu.CPDLC.closeCurrent();
			}
		} else { # response selection
			m.selected = label;
			me.refresh();
		}
	},
	showNextMessage: func() {}, # old FG-internal CPDLC path, not used with Hoppie
	clearMessage: func() {
		atsu.CPDLC.closeCurrent();
	},
	updateActiveATC: func() {
		if (me.showingMessage) return;
		me["Line2"].hide();
		me["Line3"].hide();
		me["Line4"].hide();
		if (CPDLCstatusNode.getValue() == 2) {
			me["Line1"].setText("ACTIVE ATC : " ~ CPDLCauthority.getValue() ~ " CTL");
			me["Line1"].show();
		} elsif (CPDLCstatusNode.getValue() == 1) {
			me["Line1"].setText("NOTIFIED TO " ~ CPDLCauthority.getValue());
			me["Line1"].show();
		} else {
			me["Line1"].hide();
		}
	},
	btnL1: func() { me.press("L1"); },
	btnL2: func() { me.press("L2"); },
	btnR1: func() { me.press("R1"); },
	btnR2: func() { me.press("R2"); },
	btnMsg: func(d) { atsu.CPDLC.msgStep(d); },
	btnPge: func(d) { atsu.CPDLC.pageStep(d); },
};

setlistener("/network/cpdlc/link/status", func() {
	if (DCDU != nil) {
		DCDU.updateActiveATC();
	}
}, 0, 0);

setlistener("/network/cpdlc/link/data-authority", func() {
	if (DCDU != nil) {
		DCDU.updateActiveATC();
	}
}, 0, 0);

var canvas_DCDU_test = {
	init: func(canvas_group, file) {
		var font_mapper = func(family, weight) {
			return "LiberationMonoCustom.ttf";
		};

		canvas.parsesvg(canvas_group, file, {"font-mapper": font_mapper});
		
		var svg_keys = me.getKeys();
		foreach(var key; svg_keys) {
			me[key] = canvas_group.getElementById(key);
		}

		me.page = canvas_group;

		return me;
	},
	new: func(canvas_group, file) {
		var m = {parents: [canvas_DCDU_test]};
		m.init(canvas_group, file);

		return m;
	},
	getKeys: func() {
		return ["Test_white","Test_text"];
	},
};

setlistener("sim/signals/fdm-initialized", func {
	DCDU_display = canvas.new({
		"name": "DCDU",
		"size": [766, 512],
		"view": [766, 512],
		"mipmapping": 1
	});
	DCDU_display.addPlacement({"node": "dcduScreenL"});
	DCDU_display.addPlacement({"node": "dcduScreenR"});
	var group_DCDU = DCDU_display.createGroup();
	var group_DCDU_test = DCDU_display.createGroup();
	
	
	DCDU = canvas_DCDU.new(group_DCDU, "Aircraft/A320-family/Models/Instruments/DCDU/DCDU.svg");
	DCDU_test = canvas_DCDU_test.new(group_DCDU_test, "Aircraft/A320-family/Models/Instruments/DCDU/DCDU-test.svg");
	
	DCDU_update.start();
	if (dcdu_rate.getValue() > 1) {
		rateApply();
	}
});

var rateApply = func {
	DCDU_update.restart(0.15 * dcdu_rate.getValue());
}

var DCDU_update = maketimer(0.15, func {
	canvas_DCDU_base.update();
});

setlistener("/systems/electrical/bus/dc-1", func() {
	canvas_DCDU_base.updateTest();
}, 0, 0);

setlistener("/systems/electrical/bus/ac-1", func() {
	canvas_DCDU_base.updateTest();
}, 0, 0);

var showDCDU = func {
	var dlg = canvas.Window.new([383, 256], "dialog").set("resize", 1);
	dlg.setCanvas(DCDU_display);
}
