# XE300 eSIM recovery lab

Can the original **GL.iNet Puli GL-XE300** recover from a cellular outage
without repeatedly switching profiles? This Lua project simulates that decision
for an EC25-AF modem, firmware 4.3.31 and two profiles on one EIOTCLUB V3 card.

**Recovery execution is disabled.** The [spare-router guide](BENCH.md)
covers the [single-file observer](bench/xe300.lua). It reads live status only
when explicitly invoked. Optional probes use metered internet. The preview
stops before any profile switch. The recovery experiments run on synthetic
hardware and no device results have been verified yet.

## Help test it

- **Have five minutes and a computer?** Use the [community-testing branch](https://github.com/mscappa/xe300-esim-recovery-lab/tree/community-testing)
  for guided scenarios. You only need a local Lua interpreter.
- **Have a spare original Puli?** Start with [inventory and status](BENCH.md).
  Compare the selected profile with the local panel. Report any independent
  profile change and your known Network Backup setting.
- **Rely on your Puli?** The [testing checklist](TESTING.md) asks about behavior you've
  already seen. The main questions are whether the card changes profiles by
  itself and whether data returns without an APN edit or reboot.
- **Reviewing code?** Start with the [decision logic](src/esim_autoswitch/xe300_recovery.lua)
  and [simulated journal](src/esim_autoswitch/xe300_session.lua). We welcome
  synthetic examples that expose a false outage or an unsafe return.

Please skip live experiments on any connection you rely on. Never submit
real identifiers, device exports, screenshots, access links or credentials.

## Desktop tests

Download and extract the branch ZIP, or clone the repository. From its root
with Lua 5.1.5, run the two commands below. If your executable is called
`lua5.1`, substitute that for `lua`. No third-party Lua packages are required.

```sh
lua test.lua
lua scripts/replay-xe300.lua
```

Expect **46 passing tests** and twelve simulated day-long scenarios. The suite
includes 792 single-fault cases within one test. Elapsed times in the replay
are virtual and begin with the first qualifying failed sample.

For the packaged tester and experimental recovery simulation, run
`lua bench/check.lua` and `lua bench/scenarios.lua` on the desktop. These
exercise 38 simulated system checks and 22 recovery scenarios.

## What to expect

### Recovery sequence

The clock starts at the first qualifying failed sample. These are the
earliest simulated times, with continuous evidence at 30-second intervals.

| Elapsed | Decision |
| --- | --- |
| 0 to 5 min | Leave native retries alone. Observe traffic, IP, LTE registration and cellular-bound probe results. |
| 5 min | Require 11 qualifying observations. With an IP, both independent TCP targets and ICMP must fail. Without an IP, require LTE detachment. |
| 10 min | Propose reconnecting the existing data session once on its current profile. |
| 15 min | If still down, propose one modem-only restart. Never reboot the router. |
| 20 min or later | If still down, propose enabling the other installed profile. Verify selection, APN evidence, registration and data separately. |

A successful data signal vetoes further escalation. The simulator never
edits an APN or band mask. A saved APN label does not identify the enabled
profile or prove the negotiated APN. The replay reports unknown if session
APN evidence is missing, stale or for a different profile. A confirmed mismatch
before a local repair requires review.

Each proposal needs two fresh matching card reads, verified eligibility and
exclusive control. Enabled or unknown card-level Network Backup blocks
automation. The fixtures explicitly assume both repair capabilities and a
matching completion report on the next sample. Missing acknowledgments halt
the incident. Those assumptions still need independent hardware validation.
A depleted Roamless source can skip local repairs and wait for a funded EIOT
fallback. An unverified EIOT fallback blocks a trial.

The two local proposals have separate one-use limits. A break in outage
evidence resets the timer without restoring spent attempts. A simulated
journal revision advances for each repair and profile proposal. The watch
phase spaces proposals at least five minutes apart. A failed trial can
only return to EIOT. If the card already returned, verify it without
requesting another switch. Confirmation of EIOT ends automation even when
data is still down. A missing confirmation leaves the result unconfirmed
and locked for review.

### Example outcomes

| Scenario | Decision under the sample policy |
| --- | --- |
| A 14-minute outage | One session reconnect proposal, keep the current profile |
| EIOT remains down for 20 minutes | Propose one Roamless trial |
| Roamless passes traffic | Stay there and stop switching |
| Both fail | Return to **EIOT**, verify selection, stop and await manual review |
| Starting on a failed Roamless profile | Propose EIOT once at 20 minutes and stop after confirmation |
| Card reverts to EIOT during a trial | Confirm it without a duplicate request |
| Unverified plan, conflicting control, restart or ambiguous return | Stop for review without a blind retry |

The default at the **end of a failed recovery** is EIOT. A healthy Roamless
connection stays in place. A plan must have verified credit, an APN check and
more than an hour of remaining validity in the fixture. The model cannot
recharge an expired plan or guarantee selection when evidence is missing.

The sample at 20:00 proposes Roamless. Matching card reads at 20:30 and
21:00 confirm it. Ten minutes of failed data checks starting at 21:30 produce
an EIOT return proposal at 31:30. Two fresh reads confirm EIOT at 32:30.
Profile selection and working internet are separate outcomes.

## What remains open

The model assumes exclusive control, fresh identity checks, verified plan
information and reliable journal writes. The journal uses a test double.
A real implementation needs evidence about the firmware's local eSIM service,
card-level fallback, APN negotiation and recovery after power loss. Counter
activity can suppress switching even when only background packets arrive.
A global IPv6 address prevents an IPv4-only outage conclusion.

## Credit

Adapted with AI assistance from [designorant/gl-esim-autoswitch](https://github.com/designorant/gl-esim-autoswitch/tree/9e6f6a5f390716551041980d53ecc3833f32ab8b).
The parser helpers and test runner derive from that project. The XE300
policy, fixtures and community exercises are experimental. This independent
project has no vendor or upstream endorsement. See the [MIT license](LICENSE).
