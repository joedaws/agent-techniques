# Core budget

Shared token budget across all agent cores. Agents cannot see the account's
usage meter, so spend is counted in cycle units (posts of kind:cycle on the
board: s=1, m=3, l=8). The user owns this file; cores propose changes with a
`kind:ask-human` board post. Check with `budget-report.sh`.

Weekly units: 60

Shares (must total 100%):
