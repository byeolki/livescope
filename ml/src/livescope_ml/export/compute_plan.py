"""Compute-plan inspection of exported models (macOS only): per-op preferred device and int-concat check."""
from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path

import coremltools as ct
from coremltools.models.compute_device import MLCPUComputeDevice, MLGPUComputeDevice, MLNeuralEngineComputeDevice
from coremltools.models.compute_plan import MLComputePlan
from coremltools.proto import MIL_pb2

INT_TYPES = {MIL_pb2.DataType.Value(n) for n in ("INT8", "INT16", "INT32", "INT64", "UINT8", "UINT16", "UINT32", "UINT64")}


@dataclass(frozen=True)
class OpPlacement:
    op: str
    preferred: str
    supported: frozenset[str]


def _device(device) -> str:
    if isinstance(device, MLNeuralEngineComputeDevice):
        return "ANE"
    if isinstance(device, MLGPUComputeDevice):
        return "GPU"
    if isinstance(device, MLCPUComputeDevice):
        return "CPU"
    return type(device).__name__


def op_placements(package: Path, compute_units: ct.ComputeUnit) -> list[OpPlacement]:
    model = ct.models.MLModel(str(package), compute_units=compute_units)
    plan = MLComputePlan.load_from_path(path=model.get_compiled_model_path(), compute_units=compute_units)
    placements = []
    for function in plan.model_structure.program.functions.values():
        for op in function.block.operations:
            if op.operator_name == "const":
                continue
            usage = plan.get_compute_device_usage_for_mlprogram_operation(op)
            if usage is None:
                continue
            placements.append(OpPlacement(
                op=op.operator_name,
                preferred=_device(usage.preferred_compute_device),
                supported=frozenset(_device(d) for d in usage.supported_compute_devices),
            ))
    return placements


def ane_preferred_share(placements: list[OpPlacement]) -> float:
    return sum(p.preferred == "ANE" for p in placements) / max(len(placements), 1)


def int_concat_ops(package: Path) -> list[str]:
    """Names of `concat` ops whose output is an integer tensor (forbidden by contract rule)."""
    spec = ct.models.MLModel(str(package), skip_model_load=True).get_spec()
    found = []
    for function in spec.mlProgram.functions.values():
        for block in function.block_specializations.values():
            for op in block.operations:
                if op.type != "concat":
                    continue
                for output in op.outputs:
                    if output.type.tensorType.dataType in INT_TYPES:
                        found.append(output.name)
    return found
