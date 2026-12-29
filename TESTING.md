# Community testing checklist

For **spare hardware only**, follow the [observer guide](BENCH.md).
For the desktop fault matrix, run `lua bench/check.lua` and
`lua bench/scenarios.lua`. Neither test needs a device. The options
below are also suitable for owners who depend on their router.

A desktop replay checks the decision logic. Existing
hardware observations help us judge its assumptions. Keep the two kinds of
evidence separate when reporting results.

## A. Desktop replay

- [ ] Use a computer with Lua 5.1.5. No router, SIM or account is needed.
- [ ] Download the [community-testing branch ZIP](https://github.com/mscappa/xe300-esim-recovery-lab/archive/refs/heads/community-testing.zip)
      or check out `community-testing`. Extract it and open a terminal in the project root.
- [ ] Run `lua -v` and record the version. Run `lua test.lua` and expect 58 passed, 0 failed.
- [ ] Run `lua scripts/replay-xe300.lua`. Compare the rows below. Times use minutes and seconds.
- [ ] On the testing branch, run `lua community.lua` and expect 15 scenarios, 0 failures.
- [ ] Report the scenario name, expected result, actual result and branch or short commit.
      If a check fails, share the smallest synthetic example you can reproduce.

For sustained outages with complete evidence, expect a session reconnect at
10:00 and a modem-only restart at 15:00 before any profile proposal. Both
are simulated. The counts below refer to **profile selections** only.

| Case | Expected profile selection or stop |
| --- | --- |
| 14 minutes down | No proposal |
| Both down from EIOT | Roamless 20:00, EIOT 31:30, confirmed EIOT and review |
| Both down from Roamless | EIOT 20:00 only, confirmed EIOT and review |
| Card returns to EIOT | One Roamless proposal, then the card returns on its own |
| Return not confirmed | Two proposals, unconfirmed hold, no third attempt |
| Roamless passes traffic | One Roamless proposal, then stop on working data |
| Card reports an error | No proposal |
| EIOT plan status unknown | No return to an unverified target |
| Unconfirmed command | One proposal, then stop |
| Native recovery | No local repairs and no profile switch |
| Modem recovers | Stop after modem recovery, no profile switch |
| External reactivation | Observe Roamless data with unknown session APN, stop without interfering |
| External EIOT, both fail | Adopt EIOT at 03:00, propose Roamless at 13:00 and one EIOT return at 24:30 |

Guided cases L through O simulate a change at 02:30 confirmed at 03:00.
Check that a working replacement is left alone, a failed replacement gets
one recovery, and an independent return to EIOT never causes a duplicate
request. Both roles are Normal Profiles. Use synthetic data for these cases.

A passing replay cannot show that a modem actually reconnected. If timings
differ, include the scenario and elapsed values only.

## B. Owner observations

**Existing observations only for this track.** Use what you already know or can see in normal
status pages. Do not interrupt service, activate a profile, change APNs,
enable remote access, install anything or induce an outage for this checklist.
Use “unknown” when the answer would require testing.

- [ ] Identify router model, modem family, firmware version and card generation.
      Distinguish the original Puli from the Puli AX.
- [ ] Describe one event. Was it a failed first activation, a restart, a
      depleted allowance or a drop after data had been working?
- [ ] Identify the initial and final profiles by provider or A/B only.
      Which source showed the active profile, the local router UI or phone app?
      Did the two agree after the event?
- [ ] Was Network Backup enabled, disabled or unknown? If the card reverted,
      did it select the last working profile or the originally supplied one?
      If those were the same, say so.
- [ ] If recovery steps were taken, which happened first? Separate a session
      reconnect, a modem-only restart, re-enabling an installed eSIM and a full
      router reboot. When did actual client data come back?
- [ ] If you previously switched while offline, was another uplink available?
      Was a manual APN change or reboot necessary? Give approximate elapsed time.
- [ ] Did a downstream client actually transfer data over cellular? Note whether
      an alternate connection could have carried it. Separate this from a green
      profile indicator or a cloud status badge.

## Share a result

Use **Issues → New issue → Community test report**. Submit one event per report.
Partial answers are welcome. Public replies should contain only the listed
categories and synthetic examples. Exclude ICCIDs, EIDs, IMSIs, IMEIs, MAC and
IP addresses, serial numbers, QR codes, APN values, account details, exact
locations, screenshots, raw logs, configuration files and remote-access links.
