"""Read one GPU's Vulkan heap budget without installing a Python GPU library."""

import ctypes as c
from ctypes.util import find_library

U32, U64, P = c.c_uint32, c.c_uint64, c.c_void_p


class Application(c.Structure):
    _fields_ = [
        ("sType", U32),
        ("pNext", P),
        ("app", c.c_char_p),
        ("appVersion", U32),
        ("engine", c.c_char_p),
        ("engineVersion", U32),
        ("apiVersion", U32),
    ]


class InstanceInfo(c.Structure):
    _fields_ = [
        ("sType", U32),
        ("pNext", P),
        ("flags", U32),
        ("app", c.POINTER(Application)),
        ("layerCount", U32),
        ("layers", P),
        ("extensionCount", U32),
        ("extensions", P),
    ]


class Heap(c.Structure):
    _fields_ = [("size", U64), ("flags", U32)]


class MemoryType(c.Structure):
    _fields_ = [("flags", U32), ("index", U32)]


class Memory(c.Structure):
    _fields_ = [
        ("typeCount", U32),
        ("types", MemoryType * 32),
        ("heapCount", U32),
        ("heaps", Heap * 16),
    ]


class Memory2(c.Structure):
    _fields_ = [("sType", U32), ("pNext", P), ("memory", Memory)]


class Budget(c.Structure):
    _fields_ = [
        ("sType", U32),
        ("pNext", P),
        ("budgets", U64 * 16),
        ("usage", U64 * 16),
    ]


class Extension(c.Structure):
    _fields_ = [("name", c.c_char * 256), ("version", U32)]


class Properties(c.Structure):
    # Prefix of VkPhysicalDeviceProperties followed by space for the driver-written limits.
    _fields_ = [
        ("apiVersion", U32),
        ("driverVersion", U32),
        ("vendor", U32),
        ("device", U32),
        ("kind", U32),
        ("name", c.c_char * 256),
        ("rest", U64 * 512),
    ]


VENDORS = {0x1002: "amd", 0x8086: "intel", 0x10DE: "nvidia", 0x106B: "apple"}


def gpu(index, vendor=None):
    loader = find_library("vulkan")
    if not loader:
        return {}
    vk = c.CDLL(loader)
    app = Application(0, None, b"AI Vault", 1, None, 0, (1 << 22) | (1 << 12))
    info = InstanceInfo(1, None, 0, c.pointer(app), 0, None, 0, None)
    instance = P()
    if vk.vkCreateInstance(c.byref(info), None, c.byref(instance)) != 0:
        return {}
    try:
        count = U32()
        if (
            vk.vkEnumeratePhysicalDevices(instance, c.byref(count), None)
            or not count.value
        ):
            return {}
        devices = (P * count.value)()
        if vk.vkEnumeratePhysicalDevices(instance, c.byref(count), devices):
            return {}
        candidates = []
        for handle in devices:
            device = P(handle)
            props = Properties()
            vk.vkGetPhysicalDeviceProperties(device, c.byref(props))
            backend = VENDORS.get(props.vendor, "vulkan")
            if props.kind in (1, 2, 3) and (not vendor or vendor == backend):
                candidates.append((device, props, backend))
        if index >= len(candidates):
            return {}
        device, props, backend = candidates[index]
        result = dict(
            backend=backend,
            gpu_api="vulkan",
            device_name=props.name.decode(errors="replace"),
            unified_memory=props.kind == 1,
        )
        if vk.vkEnumerateDeviceExtensionProperties(device, None, c.byref(count), None):
            return result
        extensions = (Extension * count.value)()
        if vk.vkEnumerateDeviceExtensionProperties(
            device, None, c.byref(count), extensions
        ):
            return result
        if not any(e.name == b"VK_EXT_memory_budget" for e in extensions):
            return result
        budget = Budget(1000237000, None)
        memory = Memory2(1000059006, c.cast(c.pointer(budget), P))
        vk.vkGetPhysicalDeviceMemoryProperties2(device, c.byref(memory))
        # A single allocation must fit a local heap. Avoid adding separate heap limits.
        heaps = [
            (h.size, min(h.size, budget.budgets[i]), budget.usage[i])
            for i, h in enumerate(memory.memory.heaps[: memory.memory.heapCount])
            if h.flags & 1 and budget.budgets[i]
        ]
        if heaps:
            capacity, limit, used = max(heaps, key=lambda row: row[1] - row[2])
            result.update(
                total_mib=capacity >> 20,
                used_mib=used >> 20,
                free_mib=max(0, limit - used) >> 20,
                available=True,
            )
        return result
    finally:
        vk.vkDestroyInstance(instance, None)
