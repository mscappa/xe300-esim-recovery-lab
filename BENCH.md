# Test on a spare Puli

**Start with `inspect`.** The question is whether the original GL-XE300 can
report the selected eSIM and LTE state correctly, including when data stops.
The tool can observe a profile change. It cannot identify who caused it.

**Experimental, tested with simulated hardware only.** The single Lua file
has no installer, background service, recovery commands or execution flag.
The status queries can occupy the modem or card service briefly. Use a
spare you can reach over local Ethernet with cellular disconnected. Never
use a production link or a device you manage only through cellular. Leave
Network Backup, APNs, bands and profiles as found. No induced outage required.

## What you need

- A spare original Puli GL-XE300 with EC25-AF, firmware 4.3.31, Lua 5.1
  and existing local shell access. Puli AX is a different router.
- For the full preview, an EIOTCLUB V3 card with BICS and Roamless installed.
  Other cards can help with inventory and reporting profile counts.
- Keep a laptop connected to the LAN. Confirm you can open the local admin
  panel with your laptop's other network connections off. Don't enable
  remote access, install missing packages or modify the firmware for this test.

## 1. Inventory and local status

1. Download this branch as a ZIP using **Code → Download ZIP**, extract it on
   your computer and review [bench/xe300.lua](bench/xe300.lua). Only that file
   goes on the spare. Record the branch and short commit on your computer.
2. Using your existing local file transfer method, copy the file to
   `/tmp/xe300-bench.lua` on the spare. First make sure that name is unused.
   No executable permission is needed. Never pipe a download into a shell.
3. Run the following from the spare's local shell. No argument prints usage
   without inspecting the system.

```sh
lua -v
lua /tmp/xe300-bench.lua inspect
```

Inspect reads the board and firmware labels, checks available tools and JSON
support, resolves the USB and driver paths, and asks ubus for network
interface status. It does not contact the eSIM service, send AT queries
or probe the internet. Check the model, firmware and USB match first.

4. If those match, the modem is idle and no one is changing profiles, run
   **one** local status check. It adds ATI, LTE registration and defined
   PDP context queries through gl_modem, interface addresses and counters,
   and a status-only request to the local eSIM service. Check whether the
   active label agrees with eSIM Manage in the local panel.

```sh
lua /tmp/xe300-bench.lua status
```

Expected labels include `profiles=2 selected_rows=1 active=eiot` or
`active=roamless`. A context being present does not identify the negotiated
APN. A single counter sample cannot establish traffic. Unknown is useful.
A missing curl can still yield modem readings but prevents a card reading.
The status request assumes a local SDK and JSON format that need verification.

## 2. Optional live preview

If status agrees with the local panel, choose **one** foreground mode. Do
not use the app or change the device during a run. Stop with Ctrl+C at any
point. Start with a few samples on a healthy link.

```sh
lua /tmp/xe300-bench.lua watch
```

This repeats local checks about every 30 seconds for up to 46 samples
(about 23 minutes). No internet probes. Receiving bytes vetoes escalation.
Sustained LTE detachment without an address can qualify as a failure.
A registered idle link stays inconclusive without probes.

**Optional external traffic.** Only if you consent to small amounts of
metered data and contact with public endpoints, use the following instead.
It tries two interface-bound HTTPS connections to 1.1.1.1 and 8.8.8.8
and a ping to 1.1.1.1 per sample. No router identifiers are sent in the
requests. Endpoints can see the connection's public source address.
Unsupported flags, command errors or global IPv6 can leave results unknown.
Independent confirmation of actual interface routing is still needed.

```sh
lua /tmp/xe300-bench.lua watch-probes
```

The `+` lines show observations. An `OBSERVED adopted` line means two
readings 30 to 45 seconds apart confirmed a different active role within
the same Normal Profile pair. The observer discards the counter delta
across the change. If the new connection works, the preview stops. With
continuous failure after confirmation, the preview can show a single
return to the previous role after 10 minutes. A change late in a run may
leave too little time to see this. A new run starts with no baseline.
No on-device state is saved. Never induce a change on a live connection.

Read `WHAT-IF` separately.
The preview uses the same policy, with hypothetical funded plans, clear
limits, verified APN compatibility, exclusive control, Network Backup off
and completed local repairs. **None of those assumptions is verified by
the preview.** A reconnect recommendation around minute 10 and a modem
restart recommendation around minute 15 do nothing. For an ordinary outage, after at least 20
minutes of qualifying failures the preview stops at the first proposed
selection. The first sample establishes a baseline. Real reattachment,
APN negotiation, rollback and persistence remain untested.

| Stop or observation | What to do |
| --- | --- |
| Mismatch, missing prerequisite, unsupported card or timeout | Stop. Report the category. Don't bypass a check. |
| `OBSERVED adopted` | Note the two role names and elapsed time. The origin of the change is unknown. |
| `profile_pair_changed` or `competing_change` | A different pair or a conflicting change stopped the run. Check the panel after stopping. |
| `selection_boundary` | Report elapsed time and proposed role. Do not perform the switch. |
| `review` or `limit` | Preview ended. Note whether known client data agreed with the observations. |
| Loss of service, conflicting readings or an unexpected change | Stop immediately. Use local access to inspect the spare. Do not retry automatically. |

## Stop and remove

Press Ctrl+C and allow outstanding bounded queries to finish. Remove only
the temporary copy you created, using the same file transfer tool or
`rm -i /tmp/xe300-bench.lua`. No settings, journal, startup job or packages
are written by the tester. Removal cannot undo a change by a carrier, card
or other controller. If the spare independently lost service, use the
owner's established local recovery procedure. Keep independent access.

## Report one result

Use the [sanitized template](.github/ISSUE_TEMPLATE/community-test.md).
Copy just the categorical results after reviewing them. No screenshots,
raw logs, identifiers, APN strings, addresses, credentials or location.
For suspected Network Backup, distinguish observation from cause. Note
the setting if already known, any app activity and any competing automation.

## 3. Desktop fault tests and future hardware gate

Run these on your computer from the extracted directory with Lua 5.1.

```sh
lua bench/check.lua
lua bench/scenarios.lua
```

Expect 43 checks against the packaged file with simulated system reads and
29 recovery scenarios. The simulator keeps an in-memory journal, checks
intent before simulated dispatch, models successful and lost replies,
and distinguishes selection from working data. The final fallback is EIOT
once, followed by review. If eligibility, ownership or selection cannot be
verified, it stops without assuming success. There is no live actuator.

Before considering separate hardware execution, verify the status schema,
offline selection support, actual probe routing and modem-only command
semantics. Establish exclusive control, independently verified credit and
cap checks, a durable lock and journal, and an operator-tested local rollback.
Then validate each operation separately under supervision, including data
in both directions and recovery after power loss. This build does not perform
those experiments.

Developers can regenerate the single file with `python3 bench/build.py` and
check it with `python3 bench/build.py --check`. The generated file includes the
MIT notice and only the observation and decision modules. No trial dispatcher
is included.
