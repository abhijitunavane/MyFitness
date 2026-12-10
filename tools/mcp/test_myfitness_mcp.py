import json
import os
import tempfile
import unittest
from datetime import date

import myfitness_mcp as m

WORKOUTS = """Date,Time,Workout,Kind,Minutes,Exercises,Active kcal,Avg heart rate,Dumbbells (kg)
2026-11-30,07:00,Bodyweight HIIT,video,28,30/37,250,140,
2026-12-01,07:00,"Standing HIIT, weights",video,35,34/36,312,138,3
2026-12-05,08:00,Brisk walk,walk,50,,180,110,
2026-12-08,07:00,"Standing HIIT, weights",video,34,36/36,320,136,4
"""
EXERCISES = """Date,Time,Workout,Number,Exercise,Avg heart rate,Peak heart rate,Dumbbells (kg),Seconds,Planned seconds
2026-12-01,07:00,"Standing HIIT, weights",30,Thrusters,160,172,3,48,50
2026-12-01,07:00,"Standing HIIT, weights",4,Front Kicks,150,160,0
2026-12-08,07:00,"Standing HIIT, weights",30,Thrusters,158,170,4
"""
BODY = """Date,Measurement,Value,Unit
2026-11-30,weight,86,kg
2026-12-07,weight,85.2,kg
2026-12-07,waist,94,cm
"""


class ServerTests(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.mkdtemp()
        for name, text in [("workouts.csv", WORKOUTS), ("exercises.csv", EXERCISES), ("body.csv", BODY)]:
            with open(os.path.join(self.dir, name), "w") as f:
                f.write(text)
        self.data = m.Data(self.dir)

    def test_summary_of_a_period(self):
        s = m.summary(self.data, start="2026-12-01", end="2026-12-07")
        self.assertEqual(s["workouts"], 2)
        self.assertEqual(s["minutes"], 85)
        self.assertEqual(s["active_kcal"], 492)
        self.assertEqual(s["by_kind"], {"video": 1, "walk": 1})

    def test_recent_workouts_newest_first(self):
        rows = m.recent_workouts(self.data, days=7, today=date(2026, 12, 9))
        self.assertEqual([r["date"] for r in rows], ["2026-12-08", "2026-12-05"])
        self.assertEqual(rows[0]["workout"], "Standing HIIT, weights")
        self.assertEqual(rows[0]["dumbbells_kg"], 4.0)

    def test_exercise_history(self):
        h = m.exercise_history(self.data, "thrusters")
        self.assertEqual([(r["date"], r["peak_heart_rate"], r["dumbbells_kg"]) for r in h], [("2026-12-01", 172, 3.0), ("2026-12-08", 170, 4.0)])
        self.assertEqual([(r["seconds"], r["planned_seconds"]) for r in h], [(48, 50), (None, None)])

    def test_hardest_exercises(self):
        rows = m.hardest_exercises(self.data, days=28, today=date(2026, 12, 9))
        self.assertEqual(rows[0], {"exercise": "Thrusters", "avg_peak_heart_rate": 171, "avg_heart_rate": 159, "times": 2})

    def test_body_log_with_change(self):
        b = m.body_log(self.data, "weight")
        self.assertEqual(len(b["entries"]), 2)
        self.assertEqual(b["change"], -0.8)

    def test_missing_folder_says_so(self):
        d = m.Data(os.path.join(self.dir, "nope"))
        with self.assertRaises(m.NoData):
            d.workouts()

    def test_json_rpc_round_trip(self):
        out = m.handle({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2025-06-18"}}, self.data)
        self.assertEqual(out["result"]["serverInfo"]["name"], "myfitness")
        tools = m.handle({"jsonrpc": "2.0", "id": 2, "method": "tools/list"}, self.data)["result"]["tools"]
        self.assertIn("summary", [t["name"] for t in tools])
        call = m.handle({"jsonrpc": "2.0", "id": 3, "method": "tools/call",
                         "params": {"name": "summary", "arguments": {"start": "2026-12-01", "end": "2026-12-07"}}}, self.data)
        self.assertEqual(json.loads(call["result"]["content"][0]["text"])["workouts"], 2)
        self.assertIsNone(m.handle({"jsonrpc": "2.0", "method": "notifications/initialized"}, self.data))
        bad = m.handle({"jsonrpc": "2.0", "id": 4, "method": "tools/call", "params": {"name": "nope", "arguments": {}}}, self.data)
        self.assertTrue(bad["result"]["isError"])


    def test_bad_files_and_messages_dont_kill_the_server(self):
        with open(os.path.join(self.dir, "workouts.csv"), "w") as f:
            f.write("Date,Workout\n2026-12-01,HIIT\n")
        out = m.handle({"jsonrpc": "2.0", "id": 5, "method": "tools/call", "params": {"name": "summary", "arguments": {}}}, self.data)
        self.assertEqual(json.loads(out["result"]["content"][0]["text"])["workouts"], 1)   # missing columns read as empty
        bad = m.handle({"jsonrpc": "2.0", "id": 8, "method": "tools/call", "params": {"name": "recent_workouts", "arguments": {"days": "x"}}}, self.data)
        self.assertTrue(bad["result"]["isError"])
        self.assertEqual(m.answer([{"jsonrpc": "2.0", "id": 6, "method": "ping"}], self.data)["error"]["code"], -32600)
        self.assertEqual(m.answer({"jsonrpc": "2.0", "id": 7, "method": "ping"}, self.data)["result"], {})

    def test_initialize_answers_a_supported_version(self):
        out = m.handle({"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "1999-01-01"}}, self.data)
        self.assertEqual(out["result"]["protocolVersion"], m.PROTOCOL_VERSION)


if __name__ == "__main__":
    unittest.main()
