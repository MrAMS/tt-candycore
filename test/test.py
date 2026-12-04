# SPDX-License-Identifier: Apache-2.0
import random

import cocotb
from cocotb.triggers import Timer


async def tick(dut):
    dut.clk.value = 0
    await Timer(50, unit="ns")
    dut.clk.value = 1
    await Timer(50, unit="ns")
    dut.clk.value = 0


async def command(dut, opcode, value):
    dut.ui_in.value = value
    dut.uio_in.value = 1 | (opcode << 1)
    await tick(dut)
    dut.uio_in.value = 0


async def read(dut, register):
    dut.uio_in.value = register << 4
    await Timer(40, unit="ns")
    return int(dut.uo_out.value)


async def result(dut, lane):
    base = 2 + 3 * lane
    value = 0
    for byte in range(3):
        value |= (await read(dut, base + byte)) << (8 * byte)
    return value


async def load(dut, words, exponent):
    await command(dut, 1, exponent & 255)
    for word in words:
        await command(dut, 2, word & 255)
        await command(dut, 3, word >> 8)


def block_sums(words):
    magnitudes = (1, 2, 4, 8, 3, 6, 0, 0)
    out = [0, 0]
    for word in words:
        magnitude = word & 7
        scale = (word >> 4) & 7
        weight = (2*magnitude, magnitude, (magnitude+1)//2,
                  (magnitude+2)//4, 0, 0, 0, 0)[scale]
        if word & 8:
            weight = -weight
        for lane in range(2):
            code = (word >> (7 + 4*lane)) & 15
            out[lane] += weight * magnitudes[code & 7] * (-1 if code & 8 else 1)
    return [x * 16 for x in out]


def signed24(x):
    return (x + (1 << 23)) % (1 << 24) - (1 << 23)


def align(x, distance):
    return 0 if distance >= 20 else x >> min(distance, 15)


@cocotb.test()
async def accumulator(dut):
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.ena.value = 1
    dut.rst_n.value = 0
    await tick(dut)
    await tick(dut)
    dut.rst_n.value = 1

    await command(dut, 4, 3)
    assert await read(dut, 0) & 8
    await command(dut, 5, 0)
    assert (await read(dut, 0) & 8) == 0

    rng = random.Random(719)
    accum, saved = [0, 0], [0, 0]
    exponent = saved_exp = 0
    for step in range(64):
        words = [0x5987] * 16 if step == 0 else [rng.randrange(32768) for _ in range(16)]
        block_exp = (0, 1, -14, 16, -4, 20, -20, 5)[step % 8]
        fresh = step % 11 == 0
        publish = step % 4 != 2
        await load(dut, words, block_exp)
        await command(dut, 4, int(fresh) | (int(publish) << 1))
        assert await read(dut, 0) & 1
        for _ in range(3):
            await tick(dut)
        assert await read(dut, 0) & 15 == 6
        delta = block_sums(words)
        next_exp = block_exp if fresh else max(exponent, block_exp)
        for lane in range(2):
            accum[lane] = signed24(delta[lane] if fresh else
                                   align(accum[lane], next_exp - exponent) +
                                   align(delta[lane], next_exp - block_exp))
        exponent = next_exp
        if publish:
            saved, saved_exp = accum.copy(), exponent
        assert await read(dut, 1) == (saved_exp & 255)
        for lane in range(2):
            assert await result(dut, lane) == saved[lane] % (1 << 24)
        if step == 0:
            assert saved == [28672, -28672]
