"""Cocotb constrained-random tests for alu_16bit, run through pytest.

    .venv/bin/python -m pytest testbench/test_alu.py -v

SEED=<n> selects a different random sequence.
"""
import os
import random
from collections import Counter, deque
from pathlib import Path

import cocotb
import pytest
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge, RisingEdge, Timer
from cocotb_tools.runner import get_runner

ROOT = Path(__file__).resolve().parent.parent
MASK = 0xFFFF
OPS = ("ADD SUB AND OR XOR NOT NAND NOR SLL SRL SRA SLT SLTU INC DEC PASS_A").split()
CORNERS = (0x0000, 0x0001, 0x7FFF, 0x8000, 0x8001, 0xFFFE, 0xFFFF, 0x5555, 0xAAAA)


def signed(x):
    return x - 0x10000 if x & 0x8000 else x


def model(op, a, b):
    """Return (result, zero, carry, overflow, negative)."""
    sa, sb, sh = signed(a), signed(b), b & 15
    arith = {
        "ADD": (a + b, sa + sb),
        "SUB": (a - b, sa - sb),
        "INC": (a + 1, sa + 1),
        "DEC": (a - 1, sa - 1),
    }
    carry = overflow = 0
    if op in arith:
        unsigned_full, signed_full = arith[op]
        r = unsigned_full & MASK
        carry = int(not 0 <= unsigned_full <= MASK)
        overflow = int(not -0x8000 <= signed_full <= 0x7FFF)
    else:
        r = {
            "AND": a & b, "OR": a | b, "XOR": a ^ b, "NOT": ~a,
            "NAND": ~(a & b), "NOR": ~(a | b),
            "SLL": a << sh, "SRL": a >> sh, "SRA": sa >> sh,
            "SLT": int(sa < sb), "SLTU": int(a < b), "PASS_A": a,
        }[op] & MASK
    return r, int(r == 0), carry, overflow, r >> 15


async def start(dut):
    cocotb.start_soon(Clock(dut.clk, 10, unit="ns").start())
    dut.rst_n.value = 0
    dut.valid_in.value = 0
    dut.opcode.value = dut.op_a.value = dut.op_b.value = 0
    for _ in range(3):
        await FallingEdge(dut.clk)
    dut.rst_n.value = 1


def outputs(dut):
    return tuple(int(s.value) for s in
                 (dut.result, dut.zero, dut.carry, dut.overflow, dut.negative))


async def run_vectors(dut, vectors, rng=None):
    """Drive vectors, with random gaps if rng is given, and check every one."""
    expected = deque()
    checked = 0

    async def monitor():
        nonlocal checked
        while checked < len(vectors):
            await RisingEdge(dut.clk)
            await Timer(1, unit="ns")
            if int(dut.valid_out.value):
                assert expected, "valid_out with no operation outstanding"
                op, a, b = expected.popleft()
                got, want = outputs(dut), model(op, a, b)
                assert got == want, f"{op} a={a:04x} b={b:04x}: got {got}, want {want}"
                checked += 1

    task = cocotb.start_soon(monitor())
    for op, a, b in vectors:
        while rng and rng.random() < 0.15:
            dut.valid_in.value = 0
            await FallingEdge(dut.clk)
        dut.valid_in.value = 1
        dut.opcode.value, dut.op_a.value, dut.op_b.value = OPS.index(op), a, b
        expected.append((op, a, b))
        await FallingEdge(dut.clk)
    dut.valid_in.value = 0
    for _ in range(3):
        await FallingEdge(dut.clk)
    assert checked == len(vectors) and not expected
    await task


@cocotb.test()
async def latency_is_two_clocks(dut):
    await start(dut)
    dut.valid_in.value, dut.opcode.value = 1, OPS.index("PASS_A")
    dut.op_a.value = 0xCAFE
    seen = []
    for _ in range(4):
        await FallingEdge(dut.clk)
        dut.valid_in.value = 0
        seen.append(int(dut.valid_out.value))
    assert seen == [0, 1, 0, 0]
    assert int(dut.result.value) == 0xCAFE


@cocotb.test()
async def corner_operands(dut):
    await start(dut)
    await run_vectors(dut, [(op, a, b) for op in OPS for a in CORNERS for b in CORNERS])


@cocotb.test()
async def constrained_random(dut):
    await start(dut)
    rng = random.Random(cocotb.RANDOM_SEED)

    def operand():
        return rng.choice(CORNERS) if rng.random() < 0.3 else rng.randrange(0x10000)

    vectors = []
    for _ in range(5000):
        op, a, b = rng.choice(OPS), operand(), operand()
        if op in ("SUB", "SLT", "SLTU") and rng.random() < 0.2:
            b = a  # equality is rare in unconstrained random
        vectors.append((op, a, b))
    await run_vectors(dut, vectors, rng)
    dut._log.info("opcode coverage: %s", dict(Counter(v[0] for v in vectors)))


@pytest.mark.parametrize("testcase", ["latency_is_two_clocks", "corner_operands",
                                      "constrained_random"])
def test_alu(testcase):
    runner = get_runner("icarus")
    build = ROOT / "build" / "cocotb" / testcase
    runner.build(sources=[ROOT / "src/alu_16bit.v"], hdl_toplevel="alu_16bit",
                 build_dir=build, timescale=("1ns", "1ps"), always=True)
    runner.test(hdl_toplevel="alu_16bit", test_module="test_alu", testcase=testcase,
                build_dir=build, test_dir=ROOT / "testbench",
                results_xml=str(build / "results.xml"),
                seed=os.environ.get("SEED", "20261230"))
