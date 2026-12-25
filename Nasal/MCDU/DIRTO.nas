# A3XX MCDU Direct To Page
# Copyright (c) 2022 Jonathan Redpath (legoboyvdlp)

var dirToFlag = 0;

var dirTo = {
	title: [nil],
	subtitle: [nil, nil],
	arrowsMatrix: [[0, 0, 0, 0, 0, 0],[0, 0, 0, 0, 0, 0]],
	arrowsColour: [["ack", "ack", "ack", "ack", "ack", "ack"],["ack", "ack", "ack", "ack", "ack", "ack"]],
	L1: [nil, nil, "ack"], # content, title, colour
	L2: [nil, nil, "ack"],
	L3: [nil, nil, "ack"],
	L4: [nil, nil, "ack"],
	L5: [nil, nil, "ack"],
	L6: [nil, nil, "ack"],
	R1: [nil, nil, "ack"],
	R2: [nil, nil, "ack"],
	R3: [nil, nil, "ack"],
	R4: [nil, nil, "ack"],
	R5: [nil, nil, "ack"],
	R6: [nil, nil, "ack"],
	scroll: 0,
	vector: [],
	index: nil,
	computer: nil,
	new: func(computer) {
		var dt = {parents:[dirTo]};
		dt.computer = computer;
		dt._setupPageWithData();
		return dt;
	},
	del: func() {
		return nil;
	},
	_setupPageWithData: func() {
		me.title = ["DIR TO"];
		me.titleColour = "wht";
		me.L1 = [" [       ]", " WAYPOINT", "blu"];
		me.L2 = [nil, " F-PLN WPTS", "blu"];
		me.L3 = [nil, nil, "blu"];
		me.L4 = [nil, nil, "blu"];
		me.L5 = [nil, nil, "blu"];
		me.R1 = ["----   ---  ", "UTC   DIST  ", "wht"];
		me.R2 = ["DIRECT TO ", nil, "blu"];
		me.R3 = ["ABEAM PTS ", "WITH        ", "blu"];
		me.R4 = ["[   ]  ", "RADIAL IN   ", "blu"];
		me.R5 = ["[   ]  ", "RADIAL OUT  ", "blu"];
		me.arrowsMatrix = [[0, 0, 0, 0, 0, 0], [0, 0, 0, 0, 0, 0]];
		me.arrowsColour = [["ack", "blu", "blu", "blu", "blu", "ack"], ["ack", "blu", "blu", "ack", "ack", "ack"]];
		me.updateFromFpln();
		me.updateTmpy();
		canvas_mcdu.pageSwitch[me.computer].setBoolValue(0);
	},
	makeTmpy: func() {
		if (!fmgc.flightPlanController.temporaryFlag[me.computer]) {
			fmgc.flightPlanController.createTemporaryFlightPlan(me.computer);
		}
		dirToFlag = 1;
	},
	insertDirTo: func() {
		dirToFlag = 0;
	},
	updateTmpy: func() {
		if (fmgc.flightPlanController.temporaryFlag[me.computer]) {
			me.L1[2] = "yel";
			me.R2[2] = "yel";
			me.arrowsMatrix[1][2] = 1;
			me.titleColour = "yel";
		} else {
			me.L1[2] = "blu";
			me.R2[2] = "blu";
			me.arrowsMatrix[1][2] = 0;
			me.titleColour = "wht";
		}
		canvas_mcdu.pageSwitch[me.computer].setBoolValue(0);
	},
	updateFromFpln: func() {
		if (canvas_mcdu.myFpln[me.computer] == nil) {
			 canvas_mcdu.myFpln[me.computer] = fplnPage.new(2, me.computer);
		}
		
		var dirToLeftIndex = 0;
		me.vector = [];
		for (var i = 1 + (me.scroll); i < size(canvas_mcdu.myFpln[me.computer].planList) - 2; i = i + 1) {
			if (canvas_mcdu.myFpln[me.computer].planList[i].wp == "PSEUDO" or canvas_mcdu.myFpln[me.computer].planList[i].wp == "STATIC" or canvas_mcdu.myFpln[me.computer].planList[i].wp.wp_name == "DISCONTINUITY" or canvas_mcdu.myFpln[me.computer].planList[i].wp.wp_name == "VECTORS" or canvas_mcdu.myFpln[me.computer].planList[i].wp.wp_name == "T-P" or canvas_mcdu.myFpln[me.computer].planList[i].wp.wp_type == "hdgToAlt") { continue; }
			if (canvas_mcdu.myFpln[me.computer].planList[i].index > fmgc.flightPlanController.arrivalIndex[2]) { continue; }
			append(me.vector, canvas_mcdu.myFpln[me.computer].planList[i].wp);
			dirToLeftIndex += 1;
			if (dirToLeftIndex == 4) { break; }
		}
		
		if (size(me.vector) > 0) {
			me.L2[0] = " " ~ me.vector[0].wp_name;
			me.arrowsMatrix[0][1] = 1;
		} else {
			me.L2[0] = nil;
			me.arrowsMatrix[0][1] = 0;
		}
		if (size(me.vector) > 1) {
			me.L3[0] = " " ~ me.vector[1].wp_name;
			me.arrowsMatrix[0][2] = 1;
		} else {
			me.L3[0] = nil;
			me.arrowsMatrix[0][2] = 0;
		}
		if (size(me.vector) > 2) {
			me.L4[0] = " " ~ me.vector[2].wp_name;
			me.arrowsMatrix[0][3] = 1;
		} else {
			me.L4[0] = nil;
			me.arrowsMatrix[0][3] = 0;
		}
		if (size(me.vector) > 3) {
			me.L5[0] = " " ~ me.vector[3].wp_name;
			me.arrowsMatrix[0][4] = 1;
		} else {
			me.L5[0] = nil;
			me.arrowsMatrix[0][4] = 0;
		}
		me.updateTmpy();
	},
	scrollUp: func() {
		if (size(canvas_mcdu.myFpln[me.computer].planList) > 4) {
			me.scroll += 1;
			if (me.scroll > size(canvas_mcdu.myFpln[me.computer].planList) - 6) {
				me.scroll = 0;
			}
		} else {
			me.scroll = 0;
		}
		me.updateFromFpln();
		canvas_mcdu.pageSwitch[me.computer].setBoolValue(0);
	},
	scrollDn: func() {
		if (size(canvas_mcdu.myFpln[me.computer].planList) > 4) {
			me.scroll -= 1;
			if (me.scroll < 0) {
				me.scroll = size(canvas_mcdu.myFpln[me.computer].planList) - 6;
			}
		} else {
			me.scroll = 0;
		}
		me.updateFromFpln();
		canvas_mcdu.pageSwitch[me.computer].setBoolValue(0);
	},
	fieldL1: func(text, override = 0, overrideIndex = -1) {
		me.restartIfRadials();
		me.makeTmpy();
		me.L1[0] = text;
		if (size(text) == 16) {
			# lat lon
			var lat = split("/", text)[0];
			var lon = split("/", text)[1];
			var latDecimal = mcdu.stringToDegrees(lat, "lat");
			var lonDecimal = mcdu.stringToDegrees(lon, "lon");
			
			if (latDecimal > 90 or latDecimal < -90 or lonDecimal > 180 or lonDecimal < -180) {
				mcdu_message(me.computer, "NOT ALLOWED");
			}
			
			var myWpLatLon = createWP(latDecimal, lonDecimal, "LL" ~ 01);
			fmgc.flightPlanController.directTo(myWpLatLon, me.computer);
			
		} elsif (size(text) == 5) {
			# fix
			var fix = findFixesByID(text);
			if (size(fix) == 0) {
				mcdu_message(me.computer, "NOT IN DATA BASE");
			}
			
			if (size(fix) == 1 or override) {
				if (!override) {
					fmgc.flightPlanController.directTo(fix[0], me.computer);
				} else {
					fmgc.flightPlanController.directTo(fix[overrideIndex], me.computer);
				}
			} elsif (size(fix) >= 1) {
				if (canvas_mcdu.myDuplicate[me.computer] != nil) {
					canvas_mcdu.myDuplicate[me.computer].del();
				}
				canvas_mcdu.myDuplicate[me.computer] = nil;
				canvas_mcdu.myDuplicate[me.computer] = mcdu.duplicateNamesPage.new(fix, 0, 0, me.computer);
				setprop("MCDU[" ~ me.computer ~ "]/page", "DUPLICATENAMES");
			}
			
		} elsif (size(text) == 4) {
			# airport
			var airport =  findAirportsByICAO(text);
			if (size(airport) == 0) {
				mcdu_message(me.computer, "NOT IN DATA BASE");
			}
			
			if (size(airport) == 1 or override) {
				if (!override) {
					fmgc.flightPlanController.directTo(airport[0], me.computer);
				} else {
					fmgc.flightPlanController.directTo(airport[overrideIndex], me.computer);
				}
			} elsif (size(airport) >= 1) {
				if (canvas_mcdu.myDuplicate[me.computer] != nil) {
					canvas_mcdu.myDuplicate[me.computer].del();
				}
				canvas_mcdu.myDuplicate[me.computer] = nil;
				canvas_mcdu.myDuplicate[me.computer] = mcdu.duplicateNamesPage.new(airport, 0, 0, me.computer);
				setprop("MCDU[" ~ me.computer ~ "]/page", "DUPLICATENAMES");
			}
			
		} elsif (size(text) == 3 or size(text) == 2) {
			# navaid
			var navaid =  findNavaidsByID(text);
			if (size(navaid) == 0) {
				mcdu_message(me.computer, "NOT IN DATA BASE");
			}
			
			if (size(navaid) == 1 or override) {
				if (!override) {
					fmgc.flightPlanController.directTo(navaid[0], me.computer);
				} else {
					fmgc.flightPlanController.directTo(navaid[overrideIndex], me.computer);
				}
			} elsif (size(navaid) >= 1) {
				if (canvas_mcdu.myDuplicate[me.computer] != nil) {
					canvas_mcdu.myDuplicate[me.computer].del();
				}
				canvas_mcdu.myDuplicate[me.computer] = nil;
				canvas_mcdu.myDuplicate[me.computer] = mcdu.duplicateNamesPage.new(navaid, 0, 0, me.computer);
				setprop("MCDU[" ~ me.computer ~ "]/page", "DUPLICATENAMES");
			}
			
		} else {
			mcdu_message(me.computer, "NOT ALLOWED");
		}
		mcdu_scratchpad.scratchpads[me.computer].empty();
	},
	leftFieldBtn: func(index) {
		me.restartIfRadials();
		me.makeTmpy();
		me.L1[0] = me.vector[index - 2].wp_name;
		fmgc.flightPlanController.directTo(me.vector[index - 2], me.computer);
		me.arrowsMatrix[0][1] = 0;
		# FIGURE OUT HOW TO MAKE IT SO IT DOESN'T DELETE THE WAYPOINTS ON DIR TO BUT DOES IN FLIGHTPLAN
		#for (var i = 2; i != 6; i = i + 1) {
		#	if (i == index) {
		#		me.arrowsMatrix[0][i - 1] = 0;
		#	} else {
		#		me.arrowsMatrix[0][i - 1] = 1;
		#	}
		#}
	},
	fieldL6: func() {
		if (fmgc.flightPlanController.temporaryFlag[me.computer] and dirToFlag) {
			dirToFlag = 0;
			fmgc.flightPlanController.destroyTemporaryFlightPlan(me.computer, 0);
			me.L1 = [" [       ]", " WAYPOINT", "blu"];
			me.R1 = ["----   ---  ", "UTC   DIST  ", "wht"];
			me.resetRadials();
		} else {
			mcdu_message(me.computer, "NOT ALLOWED");
		}
	},
	fieldR6: func() {
		if (fmgc.flightPlanController.temporaryFlag[me.computer] and dirToFlag) {
			dirToFlag = 0;
			fmgc.flightPlanController.destroyTemporaryFlightPlan(me.computer, 1);
			fmgc.Input.lat.setValue(1);
			me.L1 = [" [       ]", " WAYPOINT", "blu"];
			me.R1 = ["----   ---  ", "UTC   DIST  ", "wht"];
			me.resetRadials();
			setprop("MCDU[" ~ me.computer ~ "]/page", "F-PLNA"); # todo - remember horizontal srcoll of f-plna?
		} else {
			mcdu_message(me.computer, "NOT ALLOWED");
		}
	},
	updateDist: func(dist) {
		me.R1 = ["----   " ~ sprintf("%.0f", dist) ~ "  ", "UTC   DIST  ", "wht"];
	},

	# --- RADIAL IN / RADIAL OUT (custom) ---
	# RADIAL IN:  entry = magnetic course flown TO the DIR TO waypoint. An "INTCPT" point is put on that
	#             inbound course so the aircraft intercepts it at about 45 deg (at least 5 NM before the fix).
	# RADIAL OUT: entry = magnetic course flown FROM the waypoint. A point "Rxxx" 50 NM out on that radial
	#             is put after the waypoint, followed by a discontinuity.
	# Entries are made in the DIR TO temporary flight plan, after selecting the waypoint; CLR removes them.
	radialIn: nil,
	radialOut: nil,
	radialOutName: nil,
	radialOutAddedDiscon: 0,
	resetRadials: func() {
		me.radialOutAddedDiscon = 0;
		me.radialIn = nil;
		me.radialOut = nil;
		me.radialOutName = nil;
		me.R4 = ["[   ]  ", "RADIAL IN   ", "blu"];
		me.R5 = ["[   ]  ", "RADIAL OUT  ", "blu"];
	},
	removeRadial: func(type) {
		var fpc = fmgc.flightPlanController;
		var plan = me.computer;
		var fp = fpc.flightplans[plan];
		if (type == "in" and me.radialIn != nil) {
			var i = fpc.DirToIndex - 1;
			if (fp.getWP(i) != nil and fp.getWP(i).wp_name == "INTCPT") {
				fp.deleteWP(i);
				fmgc.windController.deleteWind(plan, i);
				fpc.DirToIndex -= 1;
			}
			me.radialIn = nil;
			me.R4 = ["[   ]  ", "RADIAL IN   ", "blu"];
		} elsif (type == "out" and me.radialOut != nil) {
			var i = fpc.DirToIndex + 1;
			if (fp.getWP(i) != nil and fp.getWP(i).wp_name == me.radialOutName) {
				fp.deleteWP(i);
				fmgc.windController.deleteWind(plan, i);
				# remove the discontinuity we added (not one that was there before)
				if (me.radialOutAddedDiscon and fp.getWP(i) != nil and fp.getWP(i).wp_name == "DISCONTINUITY") {
					fp.deleteWP(i);
				}
			}
			me.radialOutAddedDiscon = 0;
			me.radialOut = nil;
			me.radialOutName = nil;
			me.R5 = ["[   ]  ", "RADIAL OUT  ", "blu"];
		}
	},
	radialEntry: func(type) {
		var fpc = fmgc.flightPlanController;
		var plan = me.computer;
		var sp = mcdu_scratchpad.scratchpads[plan].scratchpad;
		if (!dirToFlag or !fpc.temporaryFlag[plan] or fpc.DirToIndex == nil) {
			mcdu_message(plan, "NOT ALLOWED"); # select the DIR TO waypoint first
			return;
		}
		var fp = fpc.flightplans[plan];
		var fix = fp.getWP(fpc.DirToIndex);
		if (fix == nil or fix.wp_name == "DISCONTINUITY") {
			mcdu_message(plan, "NOT ALLOWED");
			return;
		}
		if (sp == "CLR") {
			me.removeRadial(type);
			mcdu_scratchpad.scratchpads[plan].empty();
			fpc.flightPlanChanged(plan);
			canvas_mcdu.pageSwitch[plan].setBoolValue(0);
			return;
		}
		if (size(sp) < 1 or size(sp) > 3 or num(sp) == nil or find(".", sp) != -1) {
			mcdu_message(plan, "FORMAT ERROR");
			return;
		}
		var crsMag = num(sp);
		if (crsMag < 0 or crsMag > 360) {
			mcdu_message(plan, "ENTRY OUT OF RANGE");
			return;
		}
		if (crsMag == 360) { crsMag = 0; }
		var fixPos = geo.Coord.new().set_latlon(fix.wp_lat, fix.wp_lon);
		var crsTrue = geo.normdeg(crsMag + magvar(fix.wp_lat, fix.wp_lon));

		if (type == "in") {
			me.removeRadial("in");
			var acft = geo.aircraft_position();
			var back = geo.normdeg(crsTrue + 180); # direction from the fix back along the inbound course
			var distNm = fixPos.distance_to(acft) / 1852;
			var ang = (fixPos.course_to(acft) - back) * D2R;
			var along = distNm * math.cos(ang);
			var xtrk = math.abs(distNm * math.sin(ang));
			var d = math.max(along - xtrk, 5); # 45 deg intercept, never closer than 5 NM to the fix
			var ip = geo.Coord.new(fixPos).apply_course_distance(back, d * 1852);
			var idx = fpc.DirToIndex;
			fp.insertWP(createWP(ip.lat(), ip.lon(), "INTCPT"), idx);
			fmgc.windController.insertWind(plan, idx, 0, "INTCPT");
			fpc.DirToIndex += 1;
			me.radialIn = crsMag;
			me.R4 = [sprintf("%03d", crsMag) ~ "  ", "RADIAL IN   ", "yel"];
		} else {
			me.removeRadial("out");
			var op = geo.Coord.new(fixPos).apply_course_distance(crsTrue, 50 * 1852);
			var name = sprintf("R%03d", crsMag);
			var idx = fpc.DirToIndex + 1;
			var rwp = createWP(op.lat(), op.lon(), name);
			rwp.fly_type = "flyOver"; # straight radial out to its end (no turn anticipation to the leg after the discontinuity)
			fp.insertWP(rwp, idx);
			fmgc.windController.insertWind(plan, idx, 0, name);
			var sizeBefore = fp.getPlanSize();
			fpc.addDiscontinuity(idx + 1, plan);
			me.radialOutAddedDiscon = fp.getPlanSize() > sizeBefore;
			me.radialOut = crsMag;
			me.radialOutName = name;
			me.R5 = [sprintf("%03d", crsMag) ~ "  ", "RADIAL OUT  ", "yel"];
		}
		mcdu_scratchpad.scratchpads[plan].empty();
		fpc.flightPlanChanged(plan);
		canvas_mcdu.pageSwitch[plan].setBoolValue(0);
	},
	# a new DIR TO waypoint while radials are set: start again from a fresh temporary flight plan
	restartIfRadials: func() {
		if (me.radialIn != nil or me.radialOut != nil) {
			if (fmgc.flightPlanController.temporaryFlag[me.computer]) {
				fmgc.flightPlanController.destroyTemporaryFlightPlan(me.computer, 0);
			}
			dirToFlag = 0;
		}
		me.resetRadials();
	},
};