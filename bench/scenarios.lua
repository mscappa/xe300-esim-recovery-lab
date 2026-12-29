-- Desktop only. Exact order, timing, outcome and selection confirmation.
package.path="bench/?.lua;src/?.lua;tests/?.lua"
package.cpath=""
local trial=require("trial")
local one="600 reconnect"
local two=one..",900 modem_restart"
local three=two..",1200 roamless"
local four=three..",1890 eiot"
local rows={
  {"both",four,"eiot_confirmed",1950},
  {"working",three,"data_seen_review",1350,"roamless"},
  {"detached",four,"eiot_confirmed",1950},
  {"lost_ack",one,"repair_uncertain",630},
  {"lost_write",two,"restart_review",1200},
  {"power_loss",two,"restart_review",1200},
  {"fallback",three,"eiot_confirmed",1530},
  {"rejected",three,"selection_rejected",1200},
  {"reconnect",one,"data_seen_review",630},
  {"modem",two,"data_seen_review",930},
  {"return_failed",four,"unconfirmed",2070,"roamless"},
  {"contention",one,"control_uncertain",900},
  {"budget",three,"preflight_failed",1860,"roamless"},
  {"unavailable",two,"offline_selection_unverified",1200},
  {"stale",two,"unexpected_card",1200},
  {"backup","","control_uncertain",0},
  {"duplicate",four,"eiot_confirmed",1950},
  {"switched_no_reply",three,"unknown_outcome",1200,"roamless"},
  {"already_roamless",two..",1200 eiot","eiot_confirmed",1260},
  {"manual_stop",two,"operator_stop",1170},
  {"false_positive","","observation_end",3600},
  {"late_data",two,"data_seen_review",1200},
  {"outside_up","","external_data_seen",180},
  {"outside_restore","780 roamless","data_seen_review",870,"roamless"},
  {"outside_both","780 roamless,1470 eiot","eiot_confirmed",1530},
  {"outside_revert","780 roamless","eiot_confirmed",900},
  {"outside_crash","","restart_review",780},
  {"outside_unconfirmed","780 roamless","unconfirmed",960},
  {"outside_repeat","","competing_change",450,"roamless"},
}
for _,case in ipairs(rows) do
  local r=trial.run(case[1])
  assert(r.trace==case[2] and r.reason==case[3] and r.last==case[4] and
    r.profile==(case[5] or "eiot") and (r.confirmed=="eiot")==(r.reason=="eiot_confirmed"),
    case[1].." "..r.trace.." "..r.reason.." "..r.last)
  print("PASS "..case[1].." | "..r.trace.." | "..r.reason)
end
print(#rows.." passed | synthetic only | no actuator")
