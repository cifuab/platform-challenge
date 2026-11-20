import copy
import sys
from pathlib import Path

import pytest

IMPL_DIR = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(IMPL_DIR / "scripts"))

import entity_factory as ef  # noqa: E402


@pytest.fixture(scope="session")
def entities() -> dict:
    return ef.load_entities()


@pytest.fixture(scope="session")
def schema() -> dict:
    return ef.load_schema()


@pytest.fixture(scope="session")
def approved_regions() -> set:
    return ef.load_approved_regions()


@pytest.fixture(scope="session")
def blueprint() -> dict:
    return ef.load_blueprint()


@pytest.fixture
def production_entity(entities) -> dict:
    """A fresh copy of a real production entity to mutate in negative tests."""
    return copy.deepcopy(entities["de"])
