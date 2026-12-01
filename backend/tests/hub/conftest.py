import pytest

from .rig import Hub


@pytest.fixture
def hub(tmp_path):
    return Hub(tmp_path)
