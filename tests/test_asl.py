import json
import re
from pathlib import Path

ASL = Path(__file__).parents[1] / "modules/pipeline/templates/pipeline.asl.json"


def test_definicion_valida_y_sin_estados_huerfanos():
    asl = json.loads(re.sub(r"\$\{\w+\}", "x", ASL.read_text(encoding="utf-8")))
    for graph in (asl, asl["States"]["ProcessFiles"]["ItemProcessor"]):
        targets = {graph["StartAt"]}
        for s in graph["States"].values():
            targets |= {s.get("Next")} | {c["Next"] for c in s.get("Catch", [])}
        assert set(graph["States"]) == targets - {None}
