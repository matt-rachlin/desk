import os

import runpod


class RunPodAPI:
    def __init__(self, api_key: str | None = None):
        self.api_key = api_key or os.environ.get("RUNPOD_API_KEY")
        if not self.api_key:
            raise ValueError("API key required: set RUNPOD_API_KEY or pass api_key")
        runpod.api_key = self.api_key

    def get_pods(self) -> list[dict]:
        return runpod.get_pods()

    def get_pod(self, pod_id: str) -> dict:
        return runpod.get_pod(pod_id)

    def create_pod(
        self,
        name: str,
        image_name: str,
        gpu_type_id: str,
        gpu_count: int = 1,
        volume_in_gb: int = 0,
        container_disk_in_gb: int = 20,
        ports: str | None = None,
        env: dict | None = None,
    ) -> dict:
        kwargs = {
            "name": name,
            "image_name": image_name,
            "gpu_type_id": gpu_type_id,
            "gpu_count": gpu_count,
            "container_disk_in_gb": container_disk_in_gb,
        }
        if volume_in_gb:
            kwargs["volume_in_gb"] = volume_in_gb
        if ports:
            kwargs["ports"] = ports
        if env:
            kwargs["env"] = env
        return runpod.create_pod(**kwargs)

    def stop_pod(self, pod_id: str) -> dict:
        return runpod.stop_pod(pod_id)

    def start_pod(self, pod_id: str, gpu_count: int = 1) -> dict:
        return runpod.resume_pod(pod_id, gpu_count=gpu_count)

    def terminate_pod(self, pod_id: str) -> dict:
        return runpod.terminate_pod(pod_id)

    def restart_pod(self, pod_id: str) -> dict:
        self.stop_pod(pod_id)
        return self.start_pod(pod_id)

    def get_gpus(self) -> list[dict]:
        return runpod.get_gpus()

    def get_gpu(self, gpu_id: str) -> dict:
        return runpod.get_gpu(gpu_id)

    def get_templates(self) -> list[dict]:
        return runpod.get_templates() if hasattr(runpod, "get_templates") else []

    def get_volumes(self) -> list[dict]:
        return runpod.get_network_volumes() if hasattr(runpod, "get_network_volumes") else []

    def get_user(self) -> dict:
        return runpod.get_user()
