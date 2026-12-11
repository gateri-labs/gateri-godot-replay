#!/usr/bin/env python3
"""Write hostile variants of a good tape into a folder, with a manifest of what each must do.

  hostile_tapes.py GOOD_TAPE OUT_DIR

Every variant is a file `<name>.json`; `manifest.tsv` has one `<name><TAB>refuse|accept` row each. `refuse` means `verify` must
exit 2 with a `SCENARIO_VERIFY refused` line and no engine error; `accept` is a variant the format allows on purpose (a field an
older tape did not write, a key a newer one may add) and must still verify. A change to the toolkit that makes a variant behave
the other way is a finding, not a test to edit.
"""
from __future__ import annotations

import copy
import json
import sys
from pathlib import Path


def main() -> int:
    source, out = Path(sys.argv[1]), Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    raw = source.read_text()
    tape = json.loads(raw)
    rows: list[tuple[str, str]] = []

    def write(name: str, value=None, text: str | None = None, expect: str = "refuse") -> None:
        (out / f"{name}.json").write_text(text if text is not None else json.dumps(value))
        rows.append((name, expect))

    def edit(name: str, change, expect: str = "refuse") -> None:
        copy_ = copy.deepcopy(tape)
        change(copy_)
        write(name, copy_, expect=expect)

    # The file itself: empty, cut short, not JSON, not an object, JSON the engine's parser refuses, nesting past its limit.
    write("file_empty", text="")
    write("file_half", text=raw[: len(raw) // 2])
    write("file_ten_bytes", text=raw[:10])
    write("file_binary", text="".join(chr(i % 256) for i in range(3000)))
    write("file_unicode_noise", text="‮﻿\u0000퟿" * 200)
    for name, text in {"array": "[]", "null": "null", "number": "42", "string": '"tape"', "object_empty": "{}"}.items():
        write(f"file_{name}", text=text)
    write("file_nan_literal", text=raw.replace('"x": 0.0', '"x": NaN', 1))
    write("file_infinity_literal", text=raw.replace('"x": 0.0', '"x": Infinity', 1))
    # The engine's own parser reads a comma before a closing brace (a measured fact, not ours to refuse): the tape still has to match.
    write("file_trailing_comma", text=raw.rstrip()[:-1] + ",}", expect="accept")
    write("file_nested_arrays", text="[" * 20000 + "]" * 20000)
    write("file_nested_objects", text='{"a":' * 20000 + "1" + "}" * 20000)

    # Every envelope version 1 to 4 and the neighbours: 1 and 2 are old formats this toolkit does not read, 3 and 4 load.
    for version in (0, 1, 2, 5, 99, -1):
        edit(f"envelope_{version}", lambda t, v=version: t.__setitem__("envelope_version", v))
    edit("envelope_3_edited", lambda t: t.__setitem__("envelope_version", 3))  # the hash covers the version
    edit("envelope_4", lambda t: t.__setitem__("envelope_version", 4), expect="accept")
    for label, value in {"string": "4", "null": None, "fraction": 4.5, "bool": True, "list": [4], "object": {"__i": 4}}.items():
        edit(f"envelope_type_{label}", lambda t, v=value: t.__setitem__("envelope_version", v))
    edit("envelope_missing", lambda t: t.pop("envelope_version"))

    # Fields an older tape did not write may be missing; a wrong type is never accepted.
    optional = {"observer_digest", "source_tape_uuid", "tape_hash", "terminal_closures"}
    for key in list(tape):
        edit(f"missing_{key}", lambda t, k=key: t.pop(k), expect="accept" if key in optional else "refuse")
        for label, value in {"string": "x", "int": 7, "list": [1], "null": None, "object": {"a": 1}}.items():
            if type(tape[key]).__name__ == {"string": "str", "int": "int", "list": "list", "null": "NoneType", "object": "dict"}[label]:
                continue
            edit(f"type_{key}_{label}", lambda t, k=key, v=value: t.__setitem__(k, v))
    for key in ("replay", "clock_segments", "checkpoint_states", "outcome", "content_hashes", "provenance"):
        edit(f"type_{key}_nested_deep", lambda t, k=key: t.__setitem__(k, json.loads("[" * 500 + "]" * 500)))
    replay = tape["replay"]
    for key in list(replay):
        edit(f"missing_replay_{key}", lambda t, k=key: t["replay"].pop(k), expect="accept" if key == "next_sequence" else "refuse")
        edit(f"type_replay_{key}_string", lambda t, k=key: t["replay"].__setitem__(k, "x"))
        edit(f"type_replay_{key}_null", lambda t, k=key: t["replay"].__setitem__(k, None))
    events = replay["events"]
    edit("events_duplicated", lambda t: t["replay"].__setitem__("events", events + events))
    edit("events_reversed", lambda t: t["replay"].__setitem__("events", list(reversed(events))))
    edit("events_empty", lambda t: t["replay"].__setitem__("events", []))
    edit("events_garbage", lambda t: t["replay"].__setitem__("events", ["x", 1, None, [], {}]))
    for label, value in {"negative": {"__i": -5}, "huge": {"__i": 2**62}, "string": "7", "fraction": 1.5, "null": None, "list": [3]}.items():
        edit(f"event_tick_{label}", lambda t, v=value: t["replay"]["events"][3].__setitem__("tick", v))
    edit("event_kind_unknown", lambda t: t["replay"]["events"][3].__setitem__("kind", "bogus"))
    edit("event_kind_number", lambda t: t["replay"]["events"][3].__setitem__("kind", 3))
    edit("event_payload_int", lambda t: t["replay"]["events"][3].__setitem__("payload", 5))
    edit("event_sequence_duplicate", lambda t: t["replay"]["events"][3].__setitem__("sequence", t["replay"]["events"][2]["sequence"]))
    edit("event_sequence_string", lambda t: t["replay"]["events"][3].__setitem__("sequence", "9"))
    edit("event_intent_string", lambda t: t["replay"]["events"][3]["payload"].__setitem__("intent", "x"))
    edit("event_actor_missing", lambda t: t["replay"]["events"][3]["payload"].pop("actor_id"))
    edit("event_actor_number", lambda t: t["replay"]["events"][3]["payload"].__setitem__("actor_id", 4))
    edit("event_schema_unknown", lambda t: t["replay"]["events"][3]["payload"].__setitem__("snapshot_schema", "nope"))
    edit("event_unknown_key", lambda t: t["replay"]["events"][3].__setitem__("unknown", 1), expect="refuse")

    # Tagged values: the file writes an integer, a vector, a quaternion, a basis and a transform as one-key objects; a tag with the
    # wrong payload is refused, never read past its end. (NaN and Infinity cannot be written in JSON: the file variants above.)
    tags = {"v2_short": {"__v2": [1]}, "v2_text": {"__v2": ["a", "b"]}, "v2_long": {"__v2": [1, 2, 3]}, "v3_short": {"__v3": [1, 2]},
            "v3_null": {"__v3": None}, "q_short": {"__q": [1, 2, 3]}, "b_text": {"__b": "x"}, "b_short": {"__b": [1] * 8},
            "t_short": {"__t": [1] * 11}, "t_nested": {"__t": [[1]] * 12}, "int_text": {"__i": "x"}, "int_fraction": {"__i": 1.5},
            "int_list": {"__i": [1]}, "int_null": {"__i": None}, "int_huge": {"__i": 1e300}, "v3_huge": {"__v3": [1e308, 1e308, 1e308]},
            # The 2D tags and the text form of a big integer: a wrong payload, a second spelling of one value, or a float that already
            # lost the low bits (a tape written before an integer past 2^53 was kept as text) is refused, never read as the number it became.
            "v2i_short": {"__v2i": [1]}, "v2i_fraction": {"__v2i": [1.5, 2]}, "v3i_short": {"__v3i": [1, 2]}, "r2_short": {"__r2": [1, 2, 3]},
            "r2i_fraction": {"__r2i": [1, 2, 3, 4.5]}, "r2i_huge": {"__r2i": [1, 2, 3, 1e12]}, "t2_short": {"__t2": [1, 2, 3, 4, 5]},
            "c_short": {"__c": [1, 2, 3]}, "c_text": {"__c": "red"}, "int_lost_float": {"__i": 2.3435182602801377e18},
            "int_text_padded": {"__i": "09007199254740993"}, "int_text_plus": {"__i": "+9007199254740993"}, "int_text_small": {"__i": "5"},
            "int_text_overflow": {"__i": "9223372036854775808"}, "int_text_float": {"__i": "1e20"}}
    for name, value in tags.items():
        edit(f"tag_initial_state_{name}", lambda t, v=value: t["replay"]["initial_state"]["walker"].__setitem__("x", copy.deepcopy(v)))
        edit(f"tag_input_{name}", lambda t, v=value: t["replay"]["events"][3]["payload"]["intent"].__setitem__("move", copy.deepcopy(v)))
        edit(f"tag_checkpoint_{name}", lambda t, v=value: t["checkpoint_states"]["30"]["walker"].__setitem__("x", copy.deepcopy(v)))

    # The header and the clocks: a tick rate of 0 or a billion, a clock that cannot advance, a future schema.
    for label, value in {"zero": {"__i": 0}, "negative": {"__i": -60}, "huge": {"__i": 10**9}, "string": "60", "fraction": 59.5}.items():
        edit(f"tick_rate_{label}", lambda t, v=value: t["replay"]["header"].__setitem__("tick_rate", v))
    edit("schema_future", lambda t: t["replay"]["header"].__setitem__("replay_schema_version", {"__i": 99}))
    edit("protocol_future", lambda t: t["replay"]["header"].__setitem__("protocol_version", {"__i": 99}))
    edit("seed_string", lambda t: t["replay"]["header"].__setitem__("session_seed", "x"))
    edit("header_unknown_key", lambda t: t["replay"]["header"].__setitem__("unknown", 1))
    edit("clock_tps_zero", lambda t: t["clock_segments"][0].__setitem__("physics_ticks_per_second", {"__i": 0}))
    edit("clock_us_zero", lambda t: t["clock_segments"][0].__setitem__("tick_gameplay_us", {"__i": 0}))
    edit("clock_scale_negative", lambda t: t["clock_segments"][0].__setitem__("engine_time_scale", -1.0))
    edit("clock_empty", lambda t: t.__setitem__("clock_segments", []))
    edit("clock_segment_text", lambda t: t.__setitem__("clock_segments", ["x"]))
    edit("clock_duplicated", lambda t: t.__setitem__("clock_segments", t["clock_segments"] * 2))

    # Checkpoints and the outcome.
    edit("checkpoint_key_text", lambda t: t.__setitem__("checkpoint_states", {"x": {"walker": {}}}))
    edit("checkpoint_value_int", lambda t: t["checkpoint_states"].__setitem__("30", 5))
    edit("checkpoint_field_string", lambda t: t["checkpoint_states"]["30"]["walker"].__setitem__("x", "x"))
    edit("checkpoint_past_end", lambda t: t["checkpoint_states"].__setitem__("99999999", {}))
    edit("checkpoint_negative_tick", lambda t: t["checkpoint_states"].__setitem__("-4", {}))
    edit("outcome_ticks_huge", lambda t: t["outcome"].__setitem__("ticks", {"__i": 10**9}))
    edit("hash_wrong", lambda t: t.__setitem__("tape_hash", "0" * 64))
    edit("scenario_hash_wrong", lambda t: t.__setitem__("scenario_content_hash", "0" * 64))
    edit("uuid_malformed", lambda t: t.__setitem__("uuid", "not-a-uuid"))
    edit("uuid_huge_string", lambda t: t.__setitem__("uuid", "x" * 200000))
    edit("kind_unknown", lambda t: t.__setitem__("kind", "bogus"))

    # A key a later version may add is tolerated; an edit to anything the hash covers is not.
    edit("unknown_top_key", lambda t: t.__setitem__("unknown_top_key", {"a": [1, 2]}), expect="accept")
    edit("provenance_edited", lambda t: t["provenance"].__setitem__("godot_version", "9.9.9"))  # the hash covers it

    (out / "manifest.tsv").write_text("".join(f"{name}\t{expect}\n" for name, expect in rows))
    print(f"{len(rows)} variants in {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
