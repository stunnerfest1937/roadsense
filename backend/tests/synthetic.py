"""Deterministic synthetic rides, identical to the Dart test helper
(roadsense_lite/test/bump_detector_test.dart: syntheticRide), so the phone and
the server can be checked against the same input and expected events.

No random module and no sin(): a fixed integer generator (LCG) and square
pulses give bit-identical numbers in Python and Dart.
"""
T0 = 1_700_000_000_000  # epoch ms
HZ = 50


def synthetic_ride(seconds, shake, shocks=(), speed=10.0, seed=7):
    """shake: noise strength (m/s^2) of the vehicle + mount.
    shocks: [(start_s, size_m_s2)] -> 0.1 s up, 0.1 s down by `size`."""
    state = seed

    def uniform():
        nonlocal state
        state = (state * 1103515245 + 12345) % 2147483648
        return state / 2147483648

    def noise():  # bell-shaped, standard deviation `shake`
        return (uniform() + uniform() + uniform() + uniform() - 2.0) * shake * 1.7320508075688772

    rows = []
    for i in range(seconds * HZ):
        off_ms = i * 20
        x, y, z = noise(), noise(), 9.81 + noise()
        for start_s, size in shocks:
            d = off_ms - int(start_s * 1000)
            if 0 <= d < 200:
                z += size if d < 100 else -size
        rows.append({"t": T0 + off_ms, "x": x, "y": y, "z": z,
                     "lat": 18.5 + speed * off_ms / 1000 / 111_320, "lon": 73.8,
                     "speed": speed, "acc": 5.0})
    return rows
