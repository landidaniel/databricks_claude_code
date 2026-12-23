"""Offline guards for the bundle conventions (no Databricks connection needed).

The catalog is the only thing that changes between targets and is decided by
the bundle (``var.catalog``). A hardcoded catalog would make a prod deploy go
green while writing into the dev catalog, so these tests fail loudly instead.
"""

import json
import pathlib
import re

import pytest
import yaml

ROOT = pathlib.Path(__file__).parent.parent
TRANSFORMATIONS = ROOT / "src" / "pipelines" / "bakehouse" / "transformations"
DASHBOARD = ROOT / "src" / "dashboards" / "bakehouse.lvdash.json"
LAYERS = ("bronze", "silver", "gold")
# The read-only source is the only catalog allowed to appear literally.
SOURCE_CATALOG = "samples"

SQL_FILES = sorted(TRANSFORMATIONS.glob("*/*.sql"))
YAML_FILES = sorted([ROOT / "databricks.yml", *(ROOT / "resources").glob("*.yml")])

CREATE_RE = re.compile(r"CREATE\s+OR\s+REFRESH\s+(?:MATERIALIZED\s+VIEW|STREAMING\s+TABLE)\s+(\S+)", re.IGNORECASE)
TABLE_REF_RE = re.compile(r"\b(?:FROM|JOIN)\s+(?:STREAM\s*\(\s*)?([`\w${}.]+)", re.IGNORECASE)
PLACEHOLDER_RE = re.compile(r"\$\{([A-Za-z_][\w.]*)\}")


def _target_catalogs() -> set[str]:
    """Concrete catalogs the targets assign to var.catalog (e.g. bakehouse_dev, bakehouse)."""
    doc = yaml.safe_load((ROOT / "databricks.yml").read_text()) or {}
    names = set()
    for target in (doc.get("targets") or {}).values():
        value = ((target or {}).get("variables") or {}).get("catalog")
        if isinstance(value, str) and "${" not in value:
            names.add(value)
    return names


def _pipeline_configuration() -> dict:
    """configuration: of the pipeline resource, found by scanning resources/*.yml."""
    for path in sorted((ROOT / "resources").glob("*.yml")):
        doc = yaml.safe_load(path.read_text()) or {}
        for spec in ((doc.get("resources") or {}).get("pipelines") or {}).values():
            return (spec or {}).get("configuration") or {}
    raise AssertionError("no pipelines: resource found in resources/*.yml")


TARGET_CATALOGS = _target_catalogs()
PIPELINE_CONFIGURATION = _pipeline_configuration()


def _leaked_catalogs(text: str) -> set[str]:
    """Target catalogs written as the ROOT qualifier of a name (catalog.schema...).

    The lookbehind avoids false positives such as the source schema in
    samples.bakehouse.sales_customers or a path like dashboards/bakehouse.lvdash.json.
    """
    return {c for c in TARGET_CATALOGS if re.search(rf"(?<![\w.${{/]){re.escape(c)}\s*\.", text)}


def _strip_sql_comments(sql: str) -> str:
    return re.sub(r"--[^\n]*", "", sql)


def test_expected_tables_exist():
    tables = {(p.parent.name, p.stem) for p in SQL_FILES}
    assert tables == {
        ("bronze", "transactions"),
        ("bronze", "franchises"),
        ("bronze", "customers"),
        ("bronze", "suppliers"),
        ("bronze", "reviews"),
        ("silver", "customers"),
        ("silver", "franchises"),
        ("silver", "transactions"),
        ("silver", "reviews_sentiment"),
        ("gold", "daily_sales_by_franchise"),
        ("gold", "sales_by_product"),
        ("gold", "franchise_performance"),
        ("gold", "sales_by_country"),
        ("gold", "top_customers"),
        ("gold", "sentiment_by_franchise"),
    }


@pytest.mark.parametrize("path", SQL_FILES, ids=lambda p: f"{p.parent.name}/{p.name}")
def test_sql_targets_are_parametrized(path: pathlib.Path):
    sql = _strip_sql_comments(path.read_text())
    layer = path.parent.name
    targets = CREATE_RE.findall(sql)
    assert len(targets) == 1, "one table per file"
    assert targets[0] == f"${{medallion_catalog}}.${{{layer}_schema}}.{path.stem}", (
        "target must be ${medallion_catalog}.${<layer>_schema}.<file name>, in its layer folder"
    )


@pytest.mark.parametrize("path", SQL_FILES, ids=lambda p: f"{p.parent.name}/{p.name}")
def test_sql_reads_use_parametrized_catalog(path: pathlib.Path):
    sql = _strip_sql_comments(path.read_text())
    assert not re.search(r"\bUSE\s+(CATALOG|SCHEMA)\b", sql, re.IGNORECASE), "USE CATALOG/SCHEMA is not allowed"
    for ref in TABLE_REF_RE.findall(sql):
        parts = ref.strip("`").split(".")
        if len(parts) == 1:
            continue  # CTE name
        assert parts[0] in ("${medallion_catalog}", SOURCE_CATALOG), f"hardcoded catalog in reference: {ref}"
        if parts[0] == "${medallion_catalog}":
            assert re.fullmatch(r"\$\{(bronze|silver|gold)_schema\}", parts[1]), f"hardcoded schema: {ref}"


@pytest.mark.parametrize("path", SQL_FILES, ids=lambda p: f"{p.parent.name}/{p.name}")
def test_table_names_do_not_repeat_layer(path: pathlib.Path):
    assert not path.stem.startswith(tuple(f"{layer}_" for layer in LAYERS))


def test_targets_define_distinct_catalogs():
    assert len(TARGET_CATALOGS) >= 2, f"each target should set its own catalog, got {TARGET_CATALOGS}"


@pytest.mark.parametrize("path", YAML_FILES + SQL_FILES + [DASHBOARD], ids=lambda p: p.name)
def test_no_target_catalog_hardcoded(path: pathlib.Path):
    """Catalog names come from the targets themselves, so a new target is covered automatically."""
    if path.name == "databricks.yml":
        return  # literal catalog values belong to targets.*.variables; see test below
    text = path.read_text()
    assert "USE CATALOG" not in text.upper(), f"USE CATALOG found in {path.name}"
    leaked = _leaked_catalogs(text)
    assert not leaked, (
        f"target catalog hardcoded in {path.name}: {leaked}; use ${{medallion_catalog}} / ${{var.catalog}}"
    )
    if path.suffix == ".yml":
        for catalog in TARGET_CATALOGS:
            assert not re.search(rf":\s*['\"]?{re.escape(catalog)}['\"]?\s*$", text, re.MULTILINE), (
                f"{path.name} sets a value to the literal catalog {catalog!r}"
            )
    # catalog_name / catalog / dataset_catalog keys must always come from var.catalog
    for key, value in re.findall(
        r"^\s*(catalog_name|catalog|dataset_catalog|medallion_catalog):[ \t]*(\S+)", text, re.MULTILINE
    ):
        assert value == "${var.catalog}", f"{key}: {value} must be ${{var.catalog}}"


@pytest.mark.parametrize("path", SQL_FILES, ids=lambda p: f"{p.parent.name}/{p.name}")
def test_sql_placeholders_declared_in_pipeline(path: pathlib.Path):
    """A typo like ${bronze_shema} deploys fine and only fails when the pipeline runs."""
    used = set(PLACEHOLDER_RE.findall(path.read_text()))
    undeclared = used - set(PIPELINE_CONFIGURATION)
    assert not undeclared, f"not declared in the pipeline configuration: {undeclared}"


def test_catalog_values_only_in_targets():
    """A literal catalog value is allowed only under targets.<name>.variables.catalog."""
    text = (ROOT / "databricks.yml").read_text()
    top_level = text.split("\ntargets:", 1)[0]
    assert not re.search(r"^[ \t]*catalog:[ \t]*(?!\$)[^\s>|]", top_level, re.MULTILINE), (
        "catalog default must not be set globally"
    )


def test_pipeline_configuration_binds_to_bundle():
    text = (ROOT / "resources" / "bakehouse.pipeline.yml").read_text()
    assert re.search(r"serverless:\s*true", text)
    assert re.search(r"medallion_catalog:\s*\$\{var\.catalog\}", text)
    for layer in LAYERS:
        assert re.search(rf"{layer}_schema:\s*\$\{{resources\.schemas\.{layer}\.name\}}", text), layer


def test_schemas_have_exact_layer_names():
    text = (ROOT / "resources" / "schemas.yml").read_text()
    for layer in LAYERS:
        assert re.search(
            rf"^    {layer}:\n      name: {layer}\n      catalog_name: \$\{{var\.catalog\}}", text, re.MULTILINE
        ), layer


def test_dashboard_queries_are_catalog_agnostic():
    dash = json.loads(DASHBOARD.read_text())
    assert dash["datasets"], "dashboard has no datasets"
    for ds in dash["datasets"]:
        assert "catalog" not in ds and "schema" not in ds, ds["name"]
        query = " ".join(ds["queryLines"])
        for ref in TABLE_REF_RE.findall(query):
            assert "." not in ref, f"{ds['name']}: qualified reference {ref}; catalog/schema come from the bundle"
    resource = (ROOT / "resources" / "bakehouse.dashboard.yml").read_text()
    assert re.search(r"dataset_catalog:\s*\$\{var\.catalog\}", resource)
    assert re.search(r"dataset_schema:\s*\$\{resources\.schemas\.gold\.name\}", resource)
