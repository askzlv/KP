# -*- coding: utf-8 -*-
from __future__ import annotations

import json
from contextlib import contextmanager
from datetime import date, datetime, time
from decimal import Decimal
from typing import Any, Iterable, Iterator, Mapping, Sequence

import pyodbc
from flask import current_app, g


def get_db() -> pyodbc.Connection:
    if "db" not in g:
        connection = pyodbc.connect(
            current_app.config["DB_CONNECTION_STRING"],
            timeout=current_app.config["DB_TIMEOUT"],
            autocommit=False,
        )
        connection.timeout = current_app.config["DB_TIMEOUT"]
        g.db = connection
    return g.db


def close_db(exception: BaseException | None = None) -> None:
    connection = g.pop("db", None)
    if connection is None:
        return
    try:
        if exception is not None:
            connection.rollback()
    except Exception:
        pass
    finally:
        try:
            connection.close()
        except Exception:
            pass


def _rows(cursor: pyodbc.Cursor) -> list[dict[str, Any]]:
    if cursor.description is None:
        return []
    columns = [column[0] for column in cursor.description]
    return [dict(zip(columns, row)) for row in cursor.fetchall()]


def query(sql: str, params: Sequence[Any] | Mapping[str, Any] = ()) -> list[dict[str, Any]]:
    cursor = get_db().cursor()
    try:
        cursor.execute(sql, params)
        return _rows(cursor)
    finally:
        cursor.close()


def query_one(
    sql: str, params: Sequence[Any] | Mapping[str, Any] = ()
) -> dict[str, Any] | None:
    rows = query(sql, params)
    return rows[0] if rows else None


def scalar(sql: str, params: Sequence[Any] | Mapping[str, Any] = ()) -> Any:
    row = query_one(sql, params)
    if not row:
        return None
    return next(iter(row.values()))


def execute(
    sql: str,
    params: Sequence[Any] | Mapping[str, Any] = (),
    *,
    commit: bool = True,
) -> int:
    connection = get_db()
    cursor = connection.cursor()
    try:
        cursor.execute(sql, params)
        rowcount = cursor.rowcount
        if commit:
            connection.commit()
        return rowcount
    except Exception:
        if commit:
            connection.rollback()
        raise
    finally:
        cursor.close()


def execute_many(
    sql: str,
    rows: Iterable[Sequence[Any]],
    *,
    commit: bool = False,
) -> int:
    connection = get_db()
    cursor = connection.cursor()
    total = 0
    try:
        for row in rows:
            cursor.execute(sql, row)
            total += max(cursor.rowcount, 0)
        if commit:
            connection.commit()
        return total
    except Exception:
        if commit:
            connection.rollback()
        raise
    finally:
        cursor.close()


def call_proc(proc: str, params: Sequence[tuple[str, Any]] = ()) -> list[dict[str, Any]]:
    placeholders = ", ".join(f"@{name}=?" for name, _ in params)
    sql = f"SET NOCOUNT ON; EXEC dbo.{proc} {placeholders}"
    cursor = get_db().cursor()
    try:
        cursor.execute(sql, [value for _, value in params])
        result = _rows(cursor)
        get_db().commit()
        return result
    except Exception:
        get_db().rollback()
        raise
    finally:
        cursor.close()


def call_proc_output(
    proc: str,
    params: Sequence[tuple[str, Any]],
    output_name: str,
    output_type: str = "INT",
) -> Any:
    placeholders = ", ".join(f"@{name}=?" for name, _ in params)
    sql = (
        f"SET NOCOUNT ON; DECLARE @out {output_type}; "
        f"EXEC dbo.{proc} {placeholders}, @{output_name}=@out OUTPUT; "
        f"SELECT @out AS [{output_name}];"
    )
    cursor = get_db().cursor()
    try:
        cursor.execute(sql, [value for _, value in params])
        row = _rows(cursor)
        get_db().commit()
        return row[0][output_name] if row else None
    except Exception:
        get_db().rollback()
        raise
    finally:
        cursor.close()


def call_proc_outputs(
    proc: str,
    params: Sequence[tuple[str, Any]],
    outputs: Sequence[tuple[str, str]],
) -> dict[str, Any]:
    placeholders = ", ".join(f"@{name}=?" for name, _ in params)
    declarations = ", ".join(
        f"@{name} {sql_type}" for name, sql_type in outputs
    )
    output_args = ", ".join(
        f"@{name}=@{name} OUTPUT" for name, _ in outputs
    )
    select_list = ", ".join(f"@{name} AS [{name}]" for name, _ in outputs)
    sql = (
        f"SET NOCOUNT ON; DECLARE {declarations}; "
        f"EXEC dbo.{proc} {placeholders}, {output_args}; "
        f"SELECT {select_list};"
    )
    cursor = get_db().cursor()
    try:
        cursor.execute(sql, [value for _, value in params])
        rows = _rows(cursor)
        get_db().commit()
        return rows[0] if rows else {}
    except Exception:
        get_db().rollback()
        raise
    finally:
        cursor.close()


@contextmanager
def transaction() -> Iterator[pyodbc.Connection]:
    connection = get_db()
    try:
        yield connection
        connection.commit()
    except Exception:
        connection.rollback()
        raise


def jsonable(value: Any) -> Any:
    if isinstance(value, dict):
        return {str(key): jsonable(item) for key, item in value.items()}
    if isinstance(value, (list, tuple)):
        return [jsonable(item) for item in value]
    if isinstance(value, Decimal):
        return float(value)
    if isinstance(value, (datetime, date, time)):
        return value.isoformat()
    if isinstance(value, bytes):
        return value.hex()
    return value


def json_dumps(value: Any) -> str:
    return json.dumps(jsonable(value), ensure_ascii=False, separators=(",", ":"))
