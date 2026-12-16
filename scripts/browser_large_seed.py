"""A deterministic, production-sized fractal seed for performance testing (P1.1).

Selected via `BROWSER_SERVER_SEED=large` in `scripts/browser_test_server.py`.
Uses the same `sweep-admin` / `sweep_admin` credentials and `SHOWCASE_ROOT_ID` root ID
as `browser_showcase_seed.py` so existing sign-in and deep-link flows work unchanged.
"""

from datetime import datetime, timedelta
import time

from scripts.browser_showcase_seed import (
    SHOWCASE_ROOT_ID,
    SWEEP_PASSWORD,
    SWEEP_USERNAME,
    _LEVELS,
)

_CHUNK = 2000


def _bulk(db, table, rows):
    for i in range(0, len(rows), _CHUNK):
        db.execute(table.insert(), rows[i:i + _CHUNK])


LARGE_TREE_ROOT_ID = "large-tree-root"
# Goals per rank under the root: 1 + 8 + 64 + 400 + 1527 = 2,000.
_LARGE_TREE_RANKS = (8, 64, 400, 1527)
_LARGE_TREE_WORDS = ("scales", "arpeggios", "voicings", "rhythm", "tone", "phrasing", "repertoire", "ear training",
                     "sight reading", "technique", "improvisation", "transcription", "comping", "timing")


def _seed_large_tree(db, Goal, GoalLevel, user, now):
    """A second, 2,000-goal fractal for the Goals tree's pan and zoom budgets (PerformanceTests' goals-gestures).

    Its own root, so the 300-goal fractal's measures stay comparable. About 30% of goals are completed, about 20%
    SMART (a description and a deadline, not tracking activities), and about 5% of the deepest goals were made this
    week, which the evidence endpoint counts as practice, so their branches glow and run the journey flow.
    """
    root = LARGE_TREE_ROOT_ID
    created = now - timedelta(days=900)
    db.add(Goal(id=root, root_id=root, owner_id=user.id, level_id="browser-ultimate-level",
                name="Master the guitar, end to end", created_at=created, started_at=created,
                description="2,000-goal benchmark fractal for the Goals tree."))
    db.flush()
    _bulk(db, GoalLevel.__table__, [{
        "id": f"large-tree-level-{rank}", "name": name, "rank": rank, "color": color, "secondary_color": secondary,
        "icon": icon, "owner_id": user.id, "root_id": root, "created_at": created, "updated_at": created,
    } for name, rank, color, secondary, icon in _LEVELS])
    db.flush()

    parents = [root]
    total = 1
    for rank, count in enumerate(_LARGE_TREE_RANKS, start=1):
        deepest = rank == len(_LARGE_TREE_RANKS)
        rows = []
        for i in range(count):
            gid = f"large-tree-g{rank}-{i}"
            done = i % 10 < 3
            smart = not done and i % 5 == 1
            recent = deepest and not done and i % 20 == 7
            made = now - timedelta(days=2) if recent else created + timedelta(days=rank * 40 + i % 300)
            topic = _LARGE_TREE_WORDS[i % len(_LARGE_TREE_WORDS)]
            # Names from a few words to a long sentence, as people write them.
            name = (f"{topic.capitalize()} {i + 1}" if i % 3 == 0
                    else f"Work on {topic} in every key, {i + 1}" if i % 3 == 1
                    else f"Get {topic} clean and relaxed at a steady tempo before moving on ({i + 1})")
            rows.append({
                "id": gid, "root_id": root, "parent_id": parents[i % len(parents)], "owner_id": user.id,
                "level_id": f"large-tree-level-{rank}", "name": name, "sort_order": i,
                "description": f"{name}: what done looks like." if smart else "",
                "track_activities": not smart, "is_smart": smart,
                "created_at": made, "updated_at": made, "started_at": made,
                "deadline": None if done else now + timedelta(days=7 + (i * 13) % 360),
                "completed": done, "completed_at": (now - timedelta(days=1 + i % 200)) if done else None,
                "completion_source": "manual" if done else None,
            })
        _bulk(db, Goal.__table__, rows)
        db.flush()
        parents = [row["id"] for row in rows]
        total += count
    return total


def seed_large(db, now, config):
    """Populate a fixed, reproducible ~3-year dataset using bulk inserts."""
    from models import (
        ActivityDefinition,
        ActivityGroup,
        ActivityInstance,
        ActivitySet,
        CircuitDefinition,
        CircuitSlot,
        Goal,
        GoalLevel,
        MetricDefinition,
        MetricValue,
        Note,
        Program,
        ProgramBlock,
        ProgramDay,
        ProgramDayOccurrenceSchedule,
        Session,
        SessionTemplate,
        User,
        activity_goal_associations,
    )

    t0 = time.perf_counter()

    user = User(
        id="sweep-admin",
        username=SWEEP_USERNAME,
        email="sweep@example.invalid",
        role="admin",
        terms_accepted_version=config.TERMS_VERSION,
        terms_accepted_at=now,
        privacy_accepted_version=config.PRIVACY_VERSION,
        privacy_accepted_at=now,
    )
    user.set_password(SWEEP_PASSWORD)
    db.add(user)
    db.flush()

    root = SHOWCASE_ROOT_ID
    db.add(Goal(
        id=root,
        root_id=root,
        owner_id=user.id,
        level_id="browser-ultimate-level",
        name="Play jazz guitar at a jam session",
        created_at=now - timedelta(days=1120),
        started_at=now - timedelta(days=1120),
        description="Large deterministic 3-year benchmark fractal.",
    ))
    db.flush()

    # 1. Goal levels (4 ranks)
    level_rows = []
    for name, rank, color, secondary, icon in _LEVELS:
        level_rows.append({
            "id": f"sweep-level-{rank}",
            "name": name,
            "rank": rank,
            "color": color,
            "secondary_color": secondary,
            "icon": icon,
            "owner_id": user.id,
            "root_id": root,
            "created_at": now - timedelta(days=1120),
            "updated_at": now - timedelta(days=1120),
        })
    _bulk(db, GoalLevel.__table__, level_rows)
    db.flush()

    # 2. Goals: 299 child goals + 1 root = 300 goals total across 4 ranks
    # 6 rank-1, 24 rank-2, 96 rank-3, 173 rank-4
    goal_rows = []
    rank1_ids = []
    for i in range(6):
        gid = f"large-g1-{i}"
        rank1_ids.append(gid)
        done = i == 5
        created = now - timedelta(days=1100 - i * 20)
        goal_rows.append({
            "id": gid, "root_id": root, "parent_id": root, "owner_id": user.id,
            "level_id": "sweep-level-1", "name": f"Long-term pillar {i + 1}",
            "description": f"Pillar {i + 1} description.", "sort_order": i,
            "created_at": created, "updated_at": created, "started_at": created,
            "deadline": None if done else now + timedelta(days=180 + i * 30),
            "completed": done, "completed_at": (now - timedelta(days=40)) if done else None,
            "completion_source": "manual" if done else None,
        })

    rank2_ids = []
    for i in range(24):
        gid = f"large-g2-{i}"
        rank2_ids.append(gid)
        parent = rank1_ids[i % len(rank1_ids)]
        done = (i % 5 == 0)
        created = now - timedelta(days=1050 - i * 10)
        goal_rows.append({
            "id": gid, "root_id": root, "parent_id": parent, "owner_id": user.id,
            "level_id": "sweep-level-2", "name": f"Mid-term milestone {i + 1}",
            "description": "", "sort_order": i,
            "created_at": created, "updated_at": created, "started_at": created,
            "deadline": None if done else now + timedelta(days=60 + (i % 6) * 15),
            "completed": done, "completed_at": (now - timedelta(days=20 + i)) if done else None,
            "completion_source": "manual" if done else None,
        })

    rank3_ids = []
    for i in range(96):
        gid = f"large-g3-{i}"
        rank3_ids.append(gid)
        parent = rank2_ids[i % len(rank2_ids)]
        done = (i % 3 == 0)
        created = now - timedelta(days=950 - i * 5)
        goal_rows.append({
            "id": gid, "root_id": root, "parent_id": parent, "owner_id": user.id,
            "level_id": "sweep-level-3", "name": f"Short-term target {i + 1}",
            "description": "", "sort_order": i,
            "created_at": created, "updated_at": created, "started_at": created,
            "deadline": None if done else now + timedelta(days=14 + (i % 10) * 7),
            "completed": done, "completed_at": (now - timedelta(days=10 + (i % 60))) if done else None,
            "completion_source": "manual" if done else None,
        })

    rank4_ids = []
    for i in range(173):
        gid = f"large-g4-{i}"
        rank4_ids.append(gid)
        parent = rank3_ids[i % len(rank3_ids)]
        done = (i % 2 == 0)
        created = now - timedelta(days=800 - (i % 400))
        goal_rows.append({
            "id": gid, "root_id": root, "parent_id": parent, "owner_id": user.id,
            "level_id": "sweep-level-4", "name": f"Immediate step {i + 1}",
            "description": "", "sort_order": i,
            "created_at": created, "updated_at": created, "started_at": created,
            "deadline": None if done else now + timedelta(days=7 + (i % 14)),
            "completed": done, "completed_at": (now - timedelta(days=2 + (i % 90))) if done else None,
            "completion_source": "manual" if done else None,
        })

    # Insert level-by-level to satisfy self-referential parent_id FK
    _bulk(db, Goal.__table__, goal_rows[:6])
    _bulk(db, Goal.__table__, goal_rows[6:30])
    _bulk(db, Goal.__table__, goal_rows[30:126])
    _bulk(db, Goal.__table__, goal_rows[126:])
    db.flush()
    all_goal_ids = [root] + rank1_ids + rank2_ids + rank3_ids + rank4_ids

    # 3. Activity groups (15 total: 10 top-level + 5 subgroups)
    group_rows = []
    group_ids = []
    for i in range(10):
        gid = f"large-group-{i}"
        group_ids.append(gid)
        group_rows.append({
            "id": gid, "root_id": root, "parent_id": None,
            "name": f"Activity Group {i + 1}", "description": f"Group {i + 1} drills",
            "sort_order": i, "created_at": now - timedelta(days=1100), "updated_at": now - timedelta(days=1100),
        })
    _bulk(db, ActivityGroup.__table__, group_rows)
    db.flush()

    subgroup_rows = []
    for i in range(5):
        gid = f"large-subgroup-{i}"
        group_ids.append(gid)
        subgroup_rows.append({
            "id": gid, "root_id": root, "parent_id": f"large-group-{i}",
            "name": f"Subgroup {i + 1}", "description": "",
            "sort_order": i, "created_at": now - timedelta(days=1090), "updated_at": now - timedelta(days=1090),
        })
    _bulk(db, ActivityGroup.__table__, subgroup_rows)
    db.flush()

    # 4. Activities (150) + metric definitions (225) + goal associations (300)
    activity_rows = []
    metric_rows = []
    assoc_rows = []
    activity_ids = []
    activity_metrics = {}
    for i in range(150):
        aid = f"large-act-{i}"
        activity_ids.append(aid)
        has_sets = (i % 2 == 0)
        group_id = group_ids[i % len(group_ids)] if i < 135 else None
        activity_rows.append({
            "id": aid, "root_id": root, "group_id": group_id,
            "name": f"Practice Drill {i + 1}", "description": f"Structured drill #{i + 1}",
            "has_sets": has_sets, "has_metrics": True, "metrics_multiplicative": False,
            "has_splits": False, "created_at": now - timedelta(days=1080), "updated_at": now - timedelta(days=1080),
        })
        m0 = f"large-metric-{i}-0"
        metric_rows.append({
            "id": m0, "activity_id": aid, "root_id": root,
            "name": "Tempo" if has_sets else "Bars", "unit": "bpm" if has_sets else "bars",
            "sort_order": 0, "is_active": True, "is_best_set_metric": True,
            "is_multiplicative": True, "track_progress": True,
        })
        if has_sets:
            m1 = f"large-metric-{i}-1"
            metric_rows.append({
                "id": m1, "activity_id": aid, "root_id": root,
                "name": "Reps", "unit": "reps",
                "sort_order": 1, "is_active": True, "is_best_set_metric": False,
                "is_multiplicative": True, "track_progress": True,
            })
            activity_metrics[aid] = (m0, m1)
        else:
            activity_metrics[aid] = (m0,)

        assoc_rows.append({"goal_id": rank3_ids[i % len(rank3_ids)], "activity_id": aid})
        assoc_rows.append({"goal_id": rank4_ids[i % len(rank4_ids)], "activity_id": aid})

    _bulk(db, ActivityDefinition.__table__, activity_rows)
    _bulk(db, MetricDefinition.__table__, metric_rows)
    _bulk(db, activity_goal_associations, assoc_rows)
    db.flush()

    # 5. Circuits (12 definitions, 36 slots)
    circuit_rows = []
    slot_rows = []
    for i in range(12):
        cid = f"large-circuit-{i}"
        circuit_rows.append({
            "id": cid, "root_id": root, "group_id": group_ids[i % 10],
            "name": f"Circuit Routine {i + 1}", "description": f"3-drill circuit {i + 1}",
            "version": 1, "created_at": now - timedelta(days=900), "updated_at": now - timedelta(days=900),
        })
        for s in range(3):
            slot_rows.append({
                "id": f"large-cslot-{i}-{s}", "circuit_definition_id": cid,
                "activity_definition_id": activity_ids[(i * 3 + s) % len(activity_ids)],
                "sort_order": s, "created_at": now - timedelta(days=900), "updated_at": now - timedelta(days=900),
            })
    _bulk(db, CircuitDefinition.__table__, circuit_rows)
    _bulk(db, CircuitSlot.__table__, slot_rows)
    db.flush()

    # 6. Templates (12)
    template_rows = []
    template_ids = []
    for i in range(12):
        tid = f"large-template-{i}"
        template_ids.append(tid)
        items = [
            {
                "type": "activity",
                "activity_definition_id": activity_ids[(i * 7 + j) % len(activity_ids)],
                "name": f"Practice Drill {((i * 7 + j) % len(activity_ids)) + 1}",
                "item_key": f"item-{j}",
            }
            for j in range(4)
        ]
        template_rows.append({
            "id": tid, "root_id": root, "name": f"Practice Template {i + 1}",
            "description": f"Standard session template {i + 1}",
            "template_data": {"sections": [{"name": "Warm-up", "items": items[:2]}, {"name": "Main", "items": items[2:]}]},
            "created_at": now - timedelta(days=1000), "updated_at": now - timedelta(days=1000),
        })
    _bulk(db, SessionTemplate.__table__, template_rows)
    db.flush()

    # 7. Sessions (1,095 = 3 years daily) + 8,000 activity instances + sets + metric values
    session_rows = []
    instance_rows = []
    set_rows = []
    metric_value_rows = []
    total_instances = 0
    target_instances = 8000

    for day_idx in range(1095):
        days_ago = day_idx + 1
        start = (now - timedelta(days=days_ago)).replace(hour=18, minute=0, second=0, microsecond=0)
        sid = f"large-session-{day_idx}"
        # 7 or 8 instances per session so 1,095 sessions hit ~8,000 instances deterministically
        remaining_sessions = 1095 - day_idx
        remaining_needed = target_instances - total_instances
        n_inst = max(1, (remaining_needed + remaining_sessions - 1) // remaining_sessions)
        n_inst = min(n_inst, 8)
        inst_ids = [f"large-inst-{day_idx}-{k}" for k in range(n_inst)]
        minutes = 30 + (day_idx * 5) % 45
        end = start + timedelta(minutes=minutes)
        session_rows.append({
            "id": sid, "root_id": root, "owner_id": user.id,
            "name": f"Practice Template {(day_idx % 12) + 1}",
            "template_id": template_ids[day_idx % 12],
            "session_start": start, "session_end": end,
            "total_duration_seconds": minutes * 60,
            "completed": True, "completed_at": end,
            "created_at": start, "updated_at": end,
            "attributes": {"session_data": {"sections": [{"id": "main", "name": "Practice", "activity_ids": inst_ids}]}},
        })
        for k, iid in enumerate(inst_ids):
            aid = activity_ids[(day_idx * 3 + k) % len(activity_ids)]
            istart = start + timedelta(minutes=k * 5)
            istop = istart + timedelta(minutes=4)
            instance_rows.append({
                "id": iid, "root_id": root, "session_id": sid, "activity_definition_id": aid,
                "completed": True, "created_at": istart, "updated_at": istop,
                "time_start": istart, "time_stop": istop, "duration_seconds": 240, "data": {},
            })
            mids = activity_metrics[aid]
            if len(mids) == 2:
                for s_idx in range(3):
                    set_id = f"{iid}-s{s_idx}"
                    set_rows.append({
                        "id": set_id, "activity_instance_id": iid, "sort_order": s_idx,
                        "status": "completed", "created_at": istart, "updated_at": istop,
                    })
                    metric_value_rows.append({
                        "activity_instance_id": iid, "activity_set_id": set_id,
                        "metric_definition_id": mids[0], "value": 100 + (day_idx % 60) + s_idx * 4,
                    })
                    metric_value_rows.append({
                        "activity_instance_id": iid, "activity_set_id": set_id,
                        "metric_definition_id": mids[1], "value": 4 + s_idx,
                    })
            else:
                metric_value_rows.append({
                    "activity_instance_id": iid, "activity_set_id": None,
                    "metric_definition_id": mids[0], "value": 8 + (day_idx + k) % 16,
                })
        total_instances += n_inst

    _bulk(db, Session.__table__, session_rows)
    _bulk(db, ActivityInstance.__table__, instance_rows)
    _bulk(db, ActivitySet.__table__, set_rows)
    _bulk(db, MetricValue.__table__, metric_value_rows)
    db.flush()

    # 8. Notes (2,000)
    note_rows = []
    for i in range(2000):
        created = now - timedelta(days=(i % 1095) + 1, minutes=i % 60)
        mod = i % 3
        if mod == 0:
            ctx_type, ctx_id, gid, sid = "goal", rank3_ids[i % len(rank3_ids)], rank3_ids[i % len(rank3_ids)], None
        elif mod == 1:
            sid_val = f"large-session-{i % 1095}"
            ctx_type, ctx_id, gid, sid = "session", sid_val, None, sid_val
        else:
            ctx_type, ctx_id, gid, sid = "root", root, None, None
        note_rows.append({
            "id": f"large-note-{i}", "root_id": root, "context_type": ctx_type,
            "context_id": ctx_id, "goal_id": gid, "session_id": sid,
            "content": f"Practice note #{i + 1}: focused on clean articulation and steady time feel.",
            "created_at": created, "updated_at": created,
        })
    _bulk(db, Note.__table__, note_rows)
    db.flush()

    # 9. Programs (6) with blocks (18), days (72), and schedules (72)
    today = now.date()
    program_rows = []
    block_rows = []
    day_rows = []
    sched_rows = []
    for p in range(6):
        pid = f"large-program-{p}"
        p_start = today - timedelta(days=180 * p + 14)
        p_end = p_start + timedelta(days=84)
        program_rows.append({
            "id": pid, "root_id": root, "name": f"Training Block {p + 1}",
            "description": f"12-week program #{p + 1}",
            "start_date": datetime.combine(p_start, datetime.min.time()),
            "end_date": datetime.combine(p_end, datetime.max.time()),
            "weekly_schedule": {}, "is_active": p == 0,
            "created_at": now - timedelta(days=180 * p + 15), "updated_at": now - timedelta(days=180 * p + 15),
        })
        for b in range(3):
            bid = f"large-block-{p}-{b}"
            b_start = p_start + timedelta(days=b * 28)
            b_end = b_start + timedelta(days=27)
            block_rows.append({
                "id": bid, "program_id": pid, "name": f"Phase {b + 1}",
                "start_date": b_start, "end_date": b_end,
            })
        for d in range(12):
            did = f"large-day-{p}-{d}"
            day_rows.append({
                "id": did, "program_id": pid, "name": f"Session Day {d + 1}", "day_number": d + 1,
            })
            sched_rows.append({
                "program_day_id": did, "date": p_start + timedelta(days=d * 3),
            })

    _bulk(db, Program.__table__, program_rows)
    _bulk(db, ProgramBlock.__table__, block_rows)
    _bulk(db, ProgramDay.__table__, day_rows)
    _bulk(db, ProgramDayOccurrenceSchedule.__table__, sched_rows)
    db.flush()

    tree_goals = _seed_large_tree(db, Goal, GoalLevel, user, now)

    elapsed = time.perf_counter() - t0
    counts = {
        "goals": len(all_goal_ids),
        "large_tree_goals": tree_goals,
        "goal_levels": len(level_rows),
        "activity_groups": len(group_ids),
        "activity_definitions": len(activity_rows),
        "metric_definitions": len(metric_rows),
        "circuit_definitions": len(circuit_rows),
        "circuit_slots": len(slot_rows),
        "session_templates": len(template_rows),
        "sessions": len(session_rows),
        "activity_instances": len(instance_rows),
        "activity_sets": len(set_rows),
        "metric_values": len(metric_value_rows),
        "notes": len(note_rows),
        "programs": len(program_rows),
        "program_blocks": len(block_rows),
        "program_days": len(day_rows),
        "program_day_schedules": len(sched_rows),
        "elapsed_seconds": round(elapsed, 2),
    }
    print(f"Large seed complete in {elapsed:.2f}s: {counts}", flush=True)
    return counts
