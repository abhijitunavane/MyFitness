# MyFitness MCP server

Lets Claude (Claude Code or Claude Desktop on the Mac) read your MyFitness log, read-only.

## How it works
1. On the iPhone: **Settings › Your data › Keep a copy in** and pick **iCloud Drive › MyFitness**
   (make the folder in the picker if it isn't there). After every workout and body entry the app
   saves `workouts.csv`, `exercises.csv` and `body.csv` there.
2. iCloud syncs the folder to the Mac at `~/Library/Mobile Documents/com~apple~CloudDocs/MyFitness`.
3. `myfitness_mcp.py` reads those files and answers Claude. It uses only Python's standard library,
   so there's nothing to install, and it never writes anything.

## Add it to Claude Code
```bash
claude mcp add myfitness --scope user -- python3 "$HOME/fitness-watch-app/tools/mcp/myfitness_mcp.py"
```
For another folder, add `-e MYFITNESS_DIR=/path/to/folder` before `--`.

## Tools
| Tool | What it answers |
|---|---|
| `summary` | Totals for a period (or everything): workouts, days trained, minutes, kcal, avg heart rate, by kind, heaviest dumbbells |
| `recent_workouts` | Each workout in the last N days |
| `exercise_history` | Every time an exercise was done: heart rate and weight |
| `hardest_exercises` | Exercises ranked by peak heart rate over the last N days |
| `body_log` | Weight or waist over time and the change |

Try: "How did my November go?", "Am I getting fitter on Thrusters?", "What's my weight trend?"

## Tests
```bash
cd tools/mcp && python3 -m unittest -v
```
