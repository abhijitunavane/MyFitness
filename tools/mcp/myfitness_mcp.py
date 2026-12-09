#!/usr/bin/env python3
"""MyFitness MCP server: lets Claude read the workout log the iPhone app keeps in iCloud Drive.

The app writes workouts.csv, exercises.csv and body.csv to the folder picked in its Settings
(iCloud Drive > MyFitness). This server reads them, read-only, and answers over MCP on stdio.
Standard library only (Python 3.9+): nothing to install.

Folder: $MYFITNESS_DIR, else ~/Library/Mobile Documents/com~apple~CloudDocs/MyFitness.
"""
import csv
import json
import os
import sys
from datetime import date, timedelta
from typing import Any, Dict, List, Optional

PROTOCOL_VERSION = "2025-06-18"
DEFAULT_DIR = os.path.expanduser("~/Library/Mobile Documents/com~apple~CloudDocs/MyFitness")


class NoData(Exception):
    pass


def _num(s: str) -> Optional[float]:
    try:
        return float(s) if s != "" else None
    except ValueError:
        return None


def _int(s: str) -> Optional[int]:
    v = _num(s)
    return int(round(v)) if v is not None else None


class Data:
    def __init__(self, folder: str):
        self.folder = folder

    def _rows(self, name: str) -> List[Dict[str, str]]:
        path = os.path.join(self.folder, name)
        if not os.path.exists(path):
            raise NoData(f"No {name} in {self.folder}. In MyFitness, Settings > Your data > Keep a copy in, "
                         "pick iCloud Drive > MyFitness (or set MYFITNESS_DIR).")
        with open(path, newline="", encoding="utf-8") as f:
            return list(csv.DictReader(f))

    def workouts(self) -> List[Dict[str, Any]]:
        out = []
        for r in self._rows("workouts.csv"):
            done, _, total = r["Exercises"].partition("/")
            out.append({"date": r["Date"], "time": r["Time"], "workout": r["Workout"], "kind": r["Kind"],
                        "minutes": _int(r["Minutes"]), "exercises_done": _int(done), "exercise_count": _int(total),
                        "active_kcal": _int(r["Active kcal"]), "avg_heart_rate": _int(r["Avg heart rate"]),
                        "dumbbells_kg": _num(r["Dumbbells (kg)"])})
        return out

    def exercises(self) -> List[Dict[str, Any]]:
        return [{"date": r["Date"], "workout": r["Workout"], "number": _int(r["Number"]), "exercise": r["Exercise"],
                 "avg_heart_rate": _int(r["Avg heart rate"]), "peak_heart_rate": _int(r["Peak heart rate"]),
                 "dumbbells_kg": _num(r["Dumbbells (kg)"])} for r in self._rows("exercises.csv")]

    def body(self) -> List[Dict[str, Any]]:
        return [{"date": r["Date"], "measurement": r["Measurement"], "value": _num(r["Value"]), "unit": r["Unit"]}
                for r in self._rows("body.csv")]


# MARK: Tools

def summary(data: Data, start: Optional[str] = None, end: Optional[str] = None) -> Dict[str, Any]:
    rows = [w for w in data.workouts() if (start is None or w["date"] >= start) and (end is None or w["date"] <= end)]
    hr = [w["avg_heart_rate"] for w in rows if w["avg_heart_rate"] is not None]
    by_kind: Dict[str, int] = {}
    for w in rows:
        by_kind[w["kind"]] = by_kind.get(w["kind"], 0) + 1
    return {"start": start, "end": end, "workouts": len(rows),
            "days_trained": len({w["date"] for w in rows}),
            "minutes": sum(w["minutes"] or 0 for w in rows),
            "active_kcal": sum(w["active_kcal"] or 0 for w in rows),
            "avg_heart_rate": round(sum(hr) / len(hr)) if hr else None,
            "by_kind": by_kind,
            "heaviest_dumbbells_kg": max((w["dumbbells_kg"] for w in rows if w["dumbbells_kg"]), default=None)}


def recent_workouts(data: Data, days: int = 14, today: Optional[date] = None) -> List[Dict[str, Any]]:
    since = ((today or date.today()) - timedelta(days=days)).isoformat()
    rows = [w for w in data.workouts() if w["date"] >= since]
    return sorted(rows, key=lambda w: (w["date"], w["time"]), reverse=True)


def exercise_history(data: Data, name: str) -> List[Dict[str, Any]]:
    key = name.strip().lower()
    rows = [e for e in data.exercises() if key in e["exercise"].lower()]
    return sorted(rows, key=lambda e: e["date"])


def hardest_exercises(data: Data, days: int = 28, limit: int = 5, today: Optional[date] = None) -> List[Dict[str, Any]]:
    since = ((today or date.today()) - timedelta(days=days)).isoformat()
    groups: Dict[str, List[Dict[str, Any]]] = {}
    for e in data.exercises():
        if e["date"] >= since and e["peak_heart_rate"] is not None:
            groups.setdefault(e["exercise"], []).append(e)
    out = []
    for name, es in groups.items():
        avgs = [e["avg_heart_rate"] for e in es if e["avg_heart_rate"] is not None]
        out.append({"exercise": name, "avg_peak_heart_rate": round(sum(e["peak_heart_rate"] for e in es) / len(es)),
                    "avg_heart_rate": round(sum(avgs) / len(avgs)) if avgs else None, "times": len(es)})
    out.sort(key=lambda r: (-r["avg_peak_heart_rate"], -(r["avg_heart_rate"] or 0), r["exercise"]))
    return out[:limit]


def body_log(data: Data, measurement: str = "weight") -> Dict[str, Any]:
    entries = sorted((b for b in data.body() if b["measurement"] == measurement), key=lambda b: b["date"])
    change = round(entries[-1]["value"] - entries[0]["value"], 1) if len(entries) >= 2 else None
    return {"measurement": measurement, "entries": entries, "change": change}


DATE = {"type": "string", "description": "YYYY-MM-DD"}
TOOLS = [
    {"name": "summary", "description": "Totals for a period of the MyFitness workout log: workouts, days trained, minutes, "
                                       "active kcal, average heart rate, by kind (video, timer, walk), heaviest dumbbells. "
                                       "Leave out start/end for everything.",
     "inputSchema": {"type": "object", "properties": {"start": DATE, "end": DATE}}, "fn": summary},
    {"name": "recent_workouts", "description": "Each workout in the last N days, newest first, with minutes, exercises done, "
                                               "kcal, average heart rate and dumbbell weight.",
     "inputSchema": {"type": "object", "properties": {"days": {"type": "integer", "default": 14}}}, "fn": recent_workouts},
    {"name": "exercise_history", "description": "Every time an exercise was done (name match, any case): date, average and "
                                                "peak heart rate, dumbbell weight.",
     "inputSchema": {"type": "object", "properties": {"name": {"type": "string"}}, "required": ["name"]},
     "fn": exercise_history},
    {"name": "hardest_exercises", "description": "Exercises ranked by peak heart rate over the last N days (default 28).",
     "inputSchema": {"type": "object", "properties": {"days": {"type": "integer", "default": 28},
                                                      "limit": {"type": "integer", "default": 5}}}, "fn": hardest_exercises},
    {"name": "body_log", "description": "Body measurements over time (weight in kg or waist in cm) and the change first to last.",
     "inputSchema": {"type": "object", "properties": {"measurement": {"type": "string", "enum": ["weight", "waist"]}}},
     "fn": body_log},
]


# MARK: JSON-RPC over stdio

def _result(id_: Any, result: Dict[str, Any]) -> Dict[str, Any]:
    return {"jsonrpc": "2.0", "id": id_, "result": result}


def handle(msg: Dict[str, Any], data: Data) -> Optional[Dict[str, Any]]:
    method, id_ = msg.get("method"), msg.get("id")
    if id_ is None:                      # a notification: no answer
        return None
    if method == "initialize":
        version = (msg.get("params") or {}).get("protocolVersion") or PROTOCOL_VERSION
        return _result(id_, {"protocolVersion": version, "capabilities": {"tools": {}},
                             "serverInfo": {"name": "myfitness", "version": "1.0"},
                             "instructions": "Read-only access to the owner's MyFitness workout log, exercises and body measurements."})
    if method == "ping":
        return _result(id_, {})
    if method == "tools/list":
        return _result(id_, {"tools": [{k: v for k, v in t.items() if k != "fn"} for t in TOOLS]})
    if method == "tools/call":
        params = msg.get("params") or {}
        tool = next((t for t in TOOLS if t["name"] == params.get("name")), None)
        if tool is None:
            return _result(id_, {"content": [{"type": "text", "text": f"Unknown tool {params.get('name')}"}], "isError": True})
        try:
            out = tool["fn"](data, **(params.get("arguments") or {}))
            return _result(id_, {"content": [{"type": "text", "text": json.dumps(out, ensure_ascii=False)}]})
        except (NoData, TypeError, ValueError) as e:
            return _result(id_, {"content": [{"type": "text", "text": str(e)}], "isError": True})
    return {"jsonrpc": "2.0", "id": id_, "error": {"code": -32601, "message": f"Method not found: {method}"}}


def main() -> None:
    data = Data(os.environ.get("MYFITNESS_DIR", DEFAULT_DIR))
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        try:
            msg = json.loads(line)
        except json.JSONDecodeError:
            continue
        out = handle(msg, data)
        if out is not None:
            sys.stdout.write(json.dumps(out) + "\n")
            sys.stdout.flush()


if __name__ == "__main__":
    main()
