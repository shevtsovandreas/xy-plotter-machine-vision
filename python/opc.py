"""Typed OPC UA access. Only the Vision outputs listed in contract.py can be written."""
import asyncio
import math
from asyncua import ua, Client
from contract import BASE, URL, NAMESPACE, INPUTS, OUTPUTS

TYPES = {name: getattr(ua.VariantType, t) for name, t in {
    "BOOL": "Boolean", "UDINT": "UInt32", "UINT": "UInt16", "INT": "Int16", "REAL": "Float"}.items()}
SCHEMA = {**INPUTS, **OUTPUTS}


def checked(name, dv):
    status = dv.StatusCode
    value = dv.Value
    raw = value.Value if value is not None else None
    kind = SCHEMA[name]
    valid = (status is not None and status.is_good() and raw is not None
             and value.VariantType == TYPES[kind])
    if valid:
        valid = (type(raw) is bool if kind == "BOOL" else
                 type(raw) is float and math.isfinite(raw) if kind == "REAL" else type(raw) is int)
    if not valid:
        raise ValueError(f"read {name} status={status} ({getattr(status, 'name', '?')}) expected={kind} value={value!r}")
    return raw


class Bus:
    async def bind(self, client):
        self.client = client
        index = await client.get_namespace_index(NAMESPACE)
        self.nodes = {n: client.get_node(ua.NodeId(BASE+n, index)) for n in SCHEMA}
        return self

    async def read(self, names=INPUTS):
        values = await self.client.read_attributes([self.nodes[n] for n in names])
        if len(values) != len(names):
            raise RuntimeError("incomplete OPC read")
        return {n: checked(n, dv) for n, dv in zip(names, values)}

    async def write(self, **data):
        def variant(n, v):
            kind = OUTPUTS[n]
            if kind == "BOOL" and type(v) is not bool:
                raise TypeError(n)
            if kind == "REAL":
                v = float(v)
                if not math.isfinite(v):
                    raise ValueError(n)
            return ua.Variant(v, TYPES[kind])
        values = [variant(n, v) for n, v in data.items()]
        statuses = await self.client.write_values([self.nodes[n] for n in data], values, raise_on_partial_error=False)
        if len(statuses) != len(data):
            raise RuntimeError("incomplete OPC write")
        bad = [f"{n} {s.name} {s}" for n, s in zip(data, statuses) if not s.is_good()]
        if bad:
            raise RuntimeError("write " + ", ".join(bad))


async def check():
    async with Client(url=URL, timeout=2) as client:
        bus = await Bus().bind(client)
        failed = []
        for name in SCHEMA:
            try:
                value = (await bus.read([name]))[name]
                access = await bus.nodes[name].get_user_access_level()
                writable = ua.AccessLevel.CurrentWrite in access
                if writable != (name in OUTPUTS):
                    raise ValueError(f"{name} unexpected write access {writable}")
                print(f"{name:24} good {SCHEMA[name]:6} {value} write={writable}")
            except Exception as exc:
                failed.append(str(exc))
        if failed:
            raise RuntimeError("\n".join(failed))


if __name__ == "__main__":
    asyncio.run(check())
