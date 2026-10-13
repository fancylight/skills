"""Read-only storage metadata checks. The project supplies actual configured clients.

No DDL, seed, cleanup, secret serialization, or business imports belong here.
The connector returns (client, actual_database); PostgreSQL's schema is explicit.
"""
from datetime import datetime, timezone


class ConfigurationError(Exception):
    """A configured connection cannot be established or does not match the contract."""


def _rows(client, sql, params):
    with client.cursor() as cursor:
        cursor.execute(sql, params)
        return cursor.fetchall()


def inspect_relational(client, item):
    database, table = item["database"], item["table"]
    if item["engine"] == "mysql":
        columns = _rows(client, "SELECT COLUMN_NAME FROM information_schema.COLUMNS "
                        "WHERE TABLE_SCHEMA=%s AND TABLE_NAME=%s", (database, table))
        indexes = _rows(client, "SELECT INDEX_NAME, COLUMN_NAME, SEQ_IN_INDEX "
                        "FROM information_schema.STATISTICS WHERE TABLE_SCHEMA=%s "
                        "AND TABLE_NAME=%s AND NON_UNIQUE=0 ORDER BY INDEX_NAME, SEQ_IN_INDEX",
                        (database, table))
    else:
        schema = item["schema"]
        columns = _rows(client, "SELECT column_name FROM information_schema.columns "
                        "WHERE table_catalog=%s AND table_schema=%s AND table_name=%s",
                        (database, schema, table))
        # Include unique indexes, not only SQL UNIQUE constraints. Partial indexes
        # cannot establish unconditional fixture uniqueness.
        indexes = _rows(client, "SELECT i.relname, a.attname, k.ordinality "
                        "FROM pg_index x JOIN pg_class t ON t.oid=x.indrelid "
                        "JOIN pg_namespace n ON n.oid=t.relnamespace "
                        "JOIN pg_class i ON i.oid=x.indexrelid "
                        "JOIN LATERAL unnest(x.indkey) WITH ORDINALITY k(attnum, ordinality) ON true "
                        "JOIN pg_attribute a ON a.attrelid=t.oid AND a.attnum=k.attnum "
                        "WHERE n.nspname=%s AND t.relname=%s AND x.indisunique AND x.indisvalid "
                        "AND x.indpred IS NULL AND x.indexprs IS NULL AND k.ordinality<=x.indnkeyatts "
                        "ORDER BY i.relname, k.ordinality", (schema, table))
    observed = {row[0] for row in columns}
    gaps = [] if observed else ["table is missing or metadata is not visible"]
    gaps += ["missing column: " + column for column in item["columns"] if column not in observed]
    grouped = {}
    for name, column, position in indexes:
        grouped.setdefault(name, []).append((int(position), column))
    unique = {tuple(column for _, column in sorted(rows)) for rows in grouped.values()}
    gaps += ["missing unique key: " + ",".join(key)
             for key in item.get("uniqueConstraints", []) if tuple(key) not in unique]
    return gaps


def inspect_mongodb(database, item):
    exists = item["table"] in database.list_collection_names()
    required = item.get("uniqueConstraints", [])
    if not exists:
        if item["collectionPolicy"] == "existing" or any(tuple(key) != ("_id",) for key in required):
            return ["required collection/indexes are missing"]
        return []  # create-on-write is deliberate; documents have no fixed columns.
    indexes = database[item["table"]].index_information()
    unique = {tuple(name for name, _ in index["key"])
              for index in indexes.values()
              if index.get("unique") and not index.get("partialFilterExpression") and not index.get("sparse")}
    unique.add(("_id",))
    return ["missing unique index: " + ",".join(key) for key in required if tuple(key) not in unique]


def check_readiness(resolved, connector, run_id, scenario_ids, connection_errors=()):
    checks = []
    for item in resolved["fixtureSchema"]:
        check = {"id": "schema-" + item["id"], "stage": "storage-metadata", "readOnly": True,
                 "result": "PASS", "category": "NONE", "detail": "required metadata verified"}
        client = None
        try:
            client, actual_database = connector(item)
            if actual_database != item["database"]:
                raise ConfigurationError("database binding differs")
            gaps = (inspect_mongodb(client, item) if item["engine"] == "mongodb"
                    else inspect_relational(client, item))
            if gaps:
                check.update(result="BLOCKED", category="DATA_SCHEMA_CONTRACT", detail="; ".join(gaps))
        except (ConfigurationError, OSError) + tuple(connection_errors):
            check.update(result="BLOCKED", category="CONFIG_INFRA",
                         detail="configured data source is unavailable or differs from the declared database")
        except Exception as exc:
            check.update(result="FAIL", category="TEST_HARNESS",
                         detail="metadata checker failed: " + type(exc).__name__)
        finally:
            if client is not None:
                try:
                    if item["engine"] == "mongodb":
                        client.client.close()
                    else:
                        client.close()
                except Exception:
                    check.update(result="FAIL", category="TEST_HARNESS", detail="metadata client cleanup failed")
        checks.append(check)
    return {"schemaVersion": 1, "mode": "runtime-readiness",
            "result": "PASS" if all(c["result"] == "PASS" for c in checks) else "BLOCKED",
            "checkedAt": datetime.now(timezone.utc).isoformat(), "runId": run_id,
            "scenarioIds": list(scenario_ids), "configurationFingerprint": resolved["configurationFingerprint"],
            "executionContractHash": resolved["executionContractHash"], "checks": checks}
