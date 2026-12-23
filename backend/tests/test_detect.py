"""Small bump vs strong impact, for any vehicle (app/detect.py)."""
import pytest

from app import detect as D
from app.features import make_windows, signed_magnitude
from tests.synthetic import T0, synthetic_ride

CAR = 0.15    # normal shake of a car with the phone in a holder (m/s^2)
SCOOTER = 1.0  # a two-wheeler's handlebar: shakes ~7x more on the same road


def windows(rows):
    return make_windows([r["t"] / 1000 for r in rows],
                        *[[r[k] for r in rows] for k in ("x", "y", "z", "lat", "lon", "speed", "acc")])


def events(rows):
    return [(round(e["t"] - T0 / 1000, 1), e["label"]) for e in D.detect_events(windows(rows))]


def test_normal_scooter_shake_is_not_a_bump():
    w = windows(synthetic_ride(120, SCOOTER))
    old_rule = sum(1 for x in w if x["ptp"] >= 2.5)   # the old fixed cut-off
    assert old_rule > 100                              # nearly every window was a "bump"
    assert D.detect_events(w) == []


def test_car_bumps():
    assert events(synthetic_ride(120, CAR)) == []
    assert events(synthetic_ride(120, CAR, [(30, 2)])) == [(30.0, "small_bump")]
    assert events(synthetic_ride(120, CAR, [(30, 8)])) == [(30.0, "strong_impact")]


def test_scooter_bumps_are_judged_against_its_own_shake():
    assert events(synthetic_ride(120, SCOOTER, [(60, 3)])) == []        # within normal shake
    assert events(synthetic_ride(120, SCOOTER, [(60, 8)])) == [(60.0, "small_bump")]
    assert events(synthetic_ride(120, SCOOTER, [(60, 18)])) == [(60.0, "strong_impact")]


def test_bump_while_still_learning_the_vehicle_is_not_lost():
    # at 8 s the floor is not known yet; with the old fixed rule this was "strong"
    assert events(synthetic_ride(120, SCOOTER, [(8, 8)])) == [(8.0, "small_bump")]


def test_same_events_as_the_phone():
    """The Dart test (test/bump_detector_test.dart) expects exactly this list
    for the same ride. Change both together."""
    ride = synthetic_ride(120, SCOOTER, [(8, 8), (40, 3), (60, 8), (90, 18)])
    assert events(ride) == [(8.0, "small_bump"), (60.0, "small_bump"), (90.0, "strong_impact")]


def test_slow_driving_is_ignored():
    assert events(synthetic_ride(120, SCOOTER, [(60, 18)], speed=1.0)) == []


def test_floor_is_the_lower_quartile_never_below_minimum():
    assert D.floor_of([]) == D.FLOOR_MIN
    assert D.floor_of([0.2, 0.3, 0.4]) == D.FLOOR_MIN
    assert D.floor_of([float(v) for v in range(1, 10)]) == 3.0   # lower quartile of 1..9


def test_hard_down_swing_is_not_folded_back():
    # gravity is known from the first samples, then the phone is thrown down at 15 m/s^2:
    # the total is 5.19 m/s^2 *upwards*; as a plain magnitude that would look like +5.19
    m = signed_magnitude([0.0] * 50 + [0.0], [0.0] * 50 + [0.0], [9.81] * 50 + [9.81 - 15])
    assert m[-1] == pytest.approx(-5.19)


def test_pause_in_the_data():
    """Same as the Dart test 'a pause in the data is fine ...'."""
    ride = synthetic_ride(120, CAR, [(30, 8), (90, 2)])
    paused = [r for r in ride if not (50_000 <= r["t"] - T0 < 70_000)]   # 20 s pause
    assert events(paused) == [(30.0, "strong_impact"), (90.0, "small_bump")]
