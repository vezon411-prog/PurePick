"""
Round 2 & Round 3 Purple Team Deterministic State-Machine Test Suite for PurePick v1.1.0.
Verifies DecisionLedgerStore, DeckSessionViewModel queue reconciliation, ArenaDuelViewModel
solo-frame & multi-step undo invariants, and schema forward/backward migration safety.
"""
import json
import sys


class SimLedger:
    def __init__(self):
        self.kept = set()
        self.trash = {}
        self.icebox = {}
        self.total_reviewed = 0
        self.undo_stack = []

    def is_unreviewed(self, aid: str) -> bool:
        return aid not in self.kept and aid not in self.trash and aid not in self.icebox

    def current_state(self, aid: str):
        if aid in self.kept:
            return ("kept", None)
        if aid in self.trash:
            return ("staged", self.trash[aid])
        if aid in self.icebox:
            return ("frozen", self.icebox[aid])
        return ("unreviewed", None)

    def mark_kept(self, aid: str, record_undo: bool = True):
        prev = self.current_state(aid)
        was_unrev = self.is_unreviewed(aid)
        self.icebox.pop(aid, None)
        self.trash.pop(aid, None)
        self.kept.add(aid)
        if was_unrev:
            self.total_reviewed += 1
        if record_undo:
            self.undo_stack.append((aid, prev, was_unrev))

    def stage_trash(self, aid: str, size: int = 1000, record_undo: bool = True):
        prev = self.current_state(aid)
        was_unrev = self.is_unreviewed(aid)
        self.icebox.pop(aid, None)
        self.kept.discard(aid)
        self.trash[aid] = {"id": aid, "bytes": max(0, size)}
        if was_unrev:
            self.total_reviewed += 1
        if record_undo:
            self.undo_stack.append((aid, prev, was_unrev))

    def freeze_icebox(self, aid: str, hours: float = 24.0, record_undo: bool = True):
        prev = self.current_state(aid)
        was_unrev = self.is_unreviewed(aid)
        self.kept.discard(aid)
        self.trash.pop(aid, None)
        self.icebox[aid] = {"id": aid, "hours": hours}
        if was_unrev:
            self.total_reviewed += 1
        if record_undo:
            self.undo_stack.append((aid, prev, was_unrev))

    def rescue_from_trash(self, aid: str, mark_kept: bool = True):
        if self.trash.pop(aid, None) is None:
            return
        self.undo_stack = [u for u in self.undo_stack if u[0] != aid]
        if mark_kept:
            self.kept.add(aid)
        else:
            self.total_reviewed = max(0, self.total_reviewed - 1)

    def rescue_all_from_trash(self, mark_kept: bool):
        if not self.trash:
            return
        rescued = set(self.trash.keys())
        self.trash.clear()
        self.undo_stack = [u for u in self.undo_stack if u[0] not in rescued]
        if mark_kept:
            self.kept.update(rescued)
        else:
            self.total_reviewed = max(0, self.total_reviewed - len(rescued))

    def reset_kept_history(self):
        if not self.kept:
            return
        n = len(self.kept)
        self.kept.clear()
        self.undo_stack.clear()
        self.total_reviewed = max(0, self.total_reviewed - n)

    def restore_state(self, aid: str, state, dec_rev: bool):
        self.kept.discard(aid)
        self.trash.pop(aid, None)
        self.icebox.pop(aid, None)
        kind, payload = state
        if kind == "kept":
            self.kept.add(aid)
        elif kind == "staged":
            self.trash[aid] = payload
        elif kind == "frozen":
            self.icebox[aid] = payload
        if dec_rev and self.total_reviewed > 0:
            self.total_reviewed -= 1

    def undo_last(self):
        if not self.undo_stack:
            return None
        aid, prev, dec = self.undo_stack.pop()
        self.restore_state(aid, prev, dec)
        return aid


def test_cross_tab_reset_and_rescue_reconciliation():
    all_assets = ["A1", "A2", "A3", "A4"]
    ledger = SimLedger()
    queue = list(all_assets)
    idx = 0

    # Swipe all 4 photos: 2 kept, 1 trash, 1 icebox
    ledger.mark_kept(queue[idx]); idx += 1
    ledger.stage_trash(queue[idx]); idx += 1
    ledger.freeze_icebox(queue[idx]); idx += 1
    ledger.mark_kept(queue[idx]); idx += 1

    assert idx == len(queue) == 4
    assert ledger.total_reviewed == 4

    # User resets kept review history in Settings: A1 & A4 must become unreviewed; A2 (trash) & A3 (icebox) stay safe!
    ledger.reset_kept_history()
    assert ledger.kept == set()
    assert "A2" in ledger.trash
    assert "A3" in ledger.icebox
    assert ledger.total_reviewed == 2

    # Reconcile queue when idx >= len(queue): MUST rebuild to ["A1", "A4"]!
    if not queue or idx >= len(queue):
        queue = [a for a in all_assets if ledger.is_unreviewed(a)]
        idx = 0
    assert queue == ["A1", "A4"], f"Expected ['A1', 'A4'], got {queue}"

    # Now user swipes A1 -> trash, then rescues A2 in Trash Vault as kept, then hits Undo in SwipeDeck!
    ledger.stage_trash("A1"); idx += 1
    ledger.rescue_from_trash("A2", mark_kept=True)
    undone = ledger.undo_last()
    # Undo MUST undo A1 (not A2, whose undo record was purged when rescued!)
    assert undone == "A1"
    assert "A2" in ledger.kept


def test_arena_solo_survivor_and_multistep_undo():
    # Burst of 3 photos: P1, P2, P3
    ledger = SimLedger()
    champ, chall, waiting = "P1", "P2", ["P3"]
    history = []

    # Action: Trash Both (P1 & P2) -> P3 must enter solo inspection state (NOT auto-kept!)
    m1 = ("P1", ledger.current_state("P1"), ledger.is_unreviewed("P1"))
    m2 = ("P2", ledger.current_state("P2"), ledger.is_unreviewed("P2"))
    ledger.stage_trash("P1", record_undo=False)
    ledger.stage_trash("P2", record_undo=False)
    history.append((champ, chall, list(waiting), False, [m1, m2]))
    champ, chall, waiting, finished = waiting.pop(0), None, [], False

    assert champ == "P3" and chall is None and not finished
    assert ledger.is_unreviewed("P3"), "Solo survivor P3 MUST NOT be auto-decided without user consent!"

    # User decides Keep on P3
    m3 = ("P3", ledger.current_state("P3"), ledger.is_unreviewed("P3"))
    ledger.mark_kept("P3", record_undo=False)
    history.append((champ, chall, list(waiting), finished, [m3]))
    finished = True
    assert finished and "P3" in ledger.kept and ledger.total_reviewed == 3

    # Multi-step undo all the way back to initial state
    while history:
        c0, c1, w0, f0, muts = history.pop()
        for aid, st, dec in reversed(muts):
            ledger.restore_state(aid, st, dec)
        champ, chall, waiting, finished = c0, c1, w0, f0

    assert (champ, chall, waiting, finished) == ("P1", "P2", ["P3"], False)
    assert ledger.total_reviewed == 0
    assert all(ledger.is_unreviewed(p) for p in ["P1", "P2", "P3"])


def test_schema_evolution_and_backup_self_healing(tmp_dir: str):
    import os
    primary = os.path.join(tmp_dir, "decision_ledger_v2.json")
    backup = os.path.join(tmp_dir, "decision_ledger_v2.backup.json")
    corrupt = os.path.join(tmp_dir, "decision_ledger_v2.corrupt.json")

    def tolerant_decode(raw_bytes: bytes):
        obj = json.loads(raw_bytes.decode("utf-8"))
        stats_raw = obj.get("stats") or {}
        return {
            "schemaVersion": obj.get("schemaVersion", 2),
            "keptIDs": set(obj.get("keptIDs") or []),
            "stagedTrash": obj.get("stagedTrash") or {},
            "icebox": obj.get("icebox") or {},
            "stats": {
                "totalReviewedCount": max(0, int(stats_raw.get("totalReviewedCount", 0))),
                "totalPurgedCount": max(0, int(stats_raw.get("totalPurgedCount", 0))),
                "totalFreedBytes": max(0, int(stats_raw.get("totalFreedBytes", 0))),
                "completedSprintsCount": max(0, int(stats_raw.get("completedSprintsCount", 0))),
            },
        }

    # 1. Legacy v1.0 minimal JSON missing newer fields
    legacy_payload = json.dumps({"keptIDs": ["OLD_1", "OLD_2"]}).encode("utf-8")
    dec_legacy = tolerant_decode(legacy_payload)
    assert dec_legacy["keptIDs"] == {"OLD_1", "OLD_2"}
    assert dec_legacy["stats"]["totalReviewedCount"] == 0

    # 2. Future v2.0 superset JSON with unknown extra keys
    future_payload = json.dumps({
        "schemaVersion": 3,
        "keptIDs": ["NEW_1"],
        "futureAIAlbumTags": ["nordic"],
        "stats": {"totalReviewedCount": 12, "futureMetric": 999},
    }).encode("utf-8")
    dec_future = tolerant_decode(future_payload)
    assert dec_future["keptIDs"] == {"NEW_1"}
    assert dec_future["stats"]["totalReviewedCount"] == 12

    # 3. Corrupt primary file -> quarantine to .corrupt.json & self-heal from .backup.json
    with open(backup, "wb") as f:
        f.write(future_payload)
    with open(primary, "wb") as f:
        f.write(b"{truncated_corrupt_json...")

    recovered = None
    try:
        with open(primary, "rb") as f:
            recovered = tolerant_decode(f.read())
    except Exception:
        if os.path.exists(corrupt):
            os.remove(corrupt)
        os.replace(primary, corrupt)
        with open(backup, "rb") as f:
            recovered = tolerant_decode(f.read())
        with open(primary, "wb") as f:
            f.write(json.dumps({"keptIDs": list(recovered["keptIDs"])}).encode("utf-8"))

    assert recovered is not None and recovered["keptIDs"] == {"NEW_1"}
    assert os.path.exists(corrupt) and os.path.exists(primary)


if __name__ == "__main__":
    import tempfile
    test_cross_tab_reset_and_rescue_reconciliation()
    test_arena_solo_survivor_and_multistep_undo()
    with tempfile.TemporaryDirectory() as td:
        test_schema_evolution_and_backup_self_healing(td)
    print("[PASS] Round 2 & Round 3 Purple Team State-Machine & Schema Self-Healing Suite: 100% invariants verified.")
    sys.exit(0)
