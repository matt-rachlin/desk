from unittest.mock import patch

import pytest

from runpod_tui.api import RunPodAPI


@pytest.fixture
def api():
    return RunPodAPI(api_key="test-key")


def test_api_sets_key(api):
    assert api.api_key == "test-key"


def test_api_from_env():
    with patch.dict("os.environ", {"RUNPOD_API_KEY": "env-key"}):
        api = RunPodAPI()
        assert api.api_key == "env-key"


def test_api_no_key_raises():
    with patch.dict("os.environ", {}, clear=True), pytest.raises(ValueError, match="API key"):
        RunPodAPI()


@patch("runpod_tui.api.runpod")
def test_get_pods(mock_runpod, api):
    mock_runpod.get_pods.return_value = [
        {"id": "pod1", "name": "test-pod", "desiredStatus": "RUNNING"}
    ]
    pods = api.get_pods()
    assert len(pods) == 1
    assert pods[0]["name"] == "test-pod"
    mock_runpod.get_pods.assert_called_once()


@patch("runpod_tui.api.runpod")
def test_get_gpus(mock_runpod, api):
    mock_runpod.get_gpus.return_value = [
        {"id": "NVIDIA A100 80GB PCIe", "displayName": "A100 80GB", "memoryInGb": 80}
    ]
    gpus = api.get_gpus()
    assert len(gpus) == 1
    assert gpus[0]["displayName"] == "A100 80GB"


@patch("runpod_tui.api.runpod")
def test_stop_pod(mock_runpod, api):
    api.stop_pod("pod1")
    mock_runpod.stop_pod.assert_called_once_with("pod1")


@patch("runpod_tui.api.runpod")
def test_start_pod(mock_runpod, api):
    api.start_pod("pod1")
    mock_runpod.resume_pod.assert_called_once_with("pod1", gpu_count=1)


@patch("runpod_tui.api.runpod")
def test_terminate_pod(mock_runpod, api):
    api.terminate_pod("pod1")
    mock_runpod.terminate_pod.assert_called_once_with("pod1")
