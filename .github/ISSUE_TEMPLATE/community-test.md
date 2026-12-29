---
name: Community test report
about: Share one sanitized spare-router observation, simulation or past incident
title: "[Test] "
---

**This report is public.** Use one event per issue. Skip unknown fields.
No screenshots, logs, identifiers, IP addresses, QR codes, configuration files,
credentials, remote links, location or account details.

- [ ] I reviewed the details below and removed all identifiers.

### Spare-router tester (skip if unused)

- Branch and short commit, mode, and stop category
- Original XE300, EC25-AF, 4.3.31 and USB match (yes, no or unknown)
- Missing tool names only
- Number of profiles, selected role and agreement with the local panel
- LTE state, RX growth and probe category (yes, no, unknown or skipped)
- Any independent change, Network Backup setting and other app activity
- First unexpected WHAT-IF step and approximate elapsed time
- Any unintended effect? Stop testing if yes. Describe it without logs.

### Desktop replay

- Branch and short commit
- Lua version
- Scenario and expected outcome
- Observed result, including elapsed times or proposal count
- Minimal synthetic reproduction, if relevant

### Existing hardware observation

- Router model, modem, firmware and card generation
- Trigger and profile sequence using provider names or A/B only
- Network Backup setting and any independent fallback
- Source of profile evidence and whether the app agreed
- Alternate uplink available at the time
- APN change or reboot required (yes, no or unknown)
- Approximate time to verified cellular traffic and how it was confirmed
