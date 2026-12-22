"""This file configures pytest, initializes Databricks Connect, and provides fixtures for Spark and loading test data."""

import csv
import json
import os
import pathlib
import sys
from contextlib import contextmanager

import pytest

# Set DATABRICKS_SKIP_CONNECT=1 (as CI does) to run only the offline tests:
# Databricks Connect is not even imported and tests using `spark` are skipped.
SKIP_CONNECT = os.environ.get("DATABRICKS_SKIP_CONNECT") == "1"


def _databricks_session():
    """Import Databricks Connect lazily, so offline runs never need it."""
    try:
        from databricks.connect import DatabricksSession
    except ImportError as e:
        raise ImportError(
            f"Databricks Connect not available ({e}).\n\nRun tests using 'uv run pytest', "
            "or set DATABRICKS_SKIP_CONNECT=1 to run only the offline tests."
        ) from e
    return DatabricksSession


@pytest.fixture()
def spark():
    """Provide a SparkSession fixture for tests.

    Minimal example:
        def test_uses_spark(spark):
            df = spark.createDataFrame([(1,)], ["x"])
            assert df.count() == 1
    """
    if SKIP_CONNECT:
        pytest.skip("DATABRICKS_SKIP_CONNECT=1: Databricks Connect disabled")
    return _databricks_session().builder.getOrCreate()


@pytest.fixture()
def load_fixture(spark):
    """Provide a callable to load JSON or CSV from fixtures/ directory.

    Example usage:

        def test_using_fixture(load_fixture):
            data = load_fixture("my_data.json")
            assert data.count() >= 1
    """

    def _loader(filename: str):
        path = pathlib.Path(__file__).parent.parent / "fixtures" / filename
        suffix = path.suffix.lower()
        if suffix == ".json":
            rows = json.loads(path.read_text())
            return spark.createDataFrame(rows)
        if suffix == ".csv":
            with path.open(newline="") as f:
                rows = list(csv.DictReader(f))
            return spark.createDataFrame(rows)
        raise ValueError(f"Unsupported fixture type for: {filename}")

    return _loader


def _enable_fallback_compute():
    """Enable serverless compute if no compute is specified."""
    from databricks.sdk import WorkspaceClient

    conf = WorkspaceClient().config
    if conf.serverless_compute_id or conf.cluster_id or os.environ.get("SPARK_REMOTE"):
        return

    url = "https://docs.databricks.com/dev-tools/databricks-connect/cluster-config"
    print("☁️ no compute specified, falling back to serverless compute", file=sys.stderr)
    print(f"  see {url} for manual configuration", file=sys.stdout)

    os.environ["DATABRICKS_SERVERLESS_COMPUTE_ID"] = "auto"


@contextmanager
def _allow_stderr_output(config: pytest.Config):
    """Temporarily disable pytest output capture."""
    capman = config.pluginmanager.get_plugin("capturemanager")
    if capman:
        with capman.global_and_fixture_disabled():
            yield
    else:
        yield


def pytest_configure(config: pytest.Config):
    """Configure pytest session."""
    if SKIP_CONNECT:
        return
    with _allow_stderr_output(config):
        _enable_fallback_compute()
        DatabricksSession = _databricks_session()

        # Initialize Spark session eagerly, so it is available even when
        # SparkSession.builder.getOrCreate() is used. For DB Connect 15+,
        # we validate version compatibility with the remote cluster.
        if hasattr(DatabricksSession.builder, "validateSession"):
            DatabricksSession.builder.validateSession().getOrCreate()
        else:
            DatabricksSession.builder.getOrCreate()
