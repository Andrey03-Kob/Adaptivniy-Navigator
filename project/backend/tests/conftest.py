import os
import sys
import tempfile
from pathlib import Path

# тесты не трогают настоящие профили: данные пишутся во временную папку
os.environ["OVZ_DATA_DIR"] = tempfile.mkdtemp(prefix="ovz-test-")
os.environ["OVZ_SERVE_FRONTEND"] = "0"
sys.path.insert(0, str(Path(__file__).resolve().parent.parent))

import pytest  # noqa: E402

from app.services.store import store  # noqa: E402


@pytest.fixture(autouse=True)
def fresh_store():
    with store.lock:
        store.reset_demo()
    yield
