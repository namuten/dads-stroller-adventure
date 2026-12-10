import math

import pytest

from geo import Projector

ORIGIN = (37.475, 127.049)
M_PER_DEG_LAT = 110_950.0  # 위도 37.5° 근처


def test_origin_is_zero():
    p = Projector(*ORIGIN)
    x, z = p.to_local(*ORIGIN)
    assert abs(x) < 1e-6 and abs(z) < 1e-6


def test_north_is_negative_z():
    p = Projector(*ORIGIN)
    x, z = p.to_local(ORIGIN[0] + 100.0 / M_PER_DEG_LAT, ORIGIN[1])
    assert z == pytest.approx(-100.0, abs=0.5)
    assert x == pytest.approx(0.0, abs=0.5)


def test_east_is_positive_x():
    p = Projector(*ORIGIN)
    deg = 100.0 / (M_PER_DEG_LAT * math.cos(math.radians(ORIGIN[0])))
    x, z = p.to_local(ORIGIN[0], ORIGIN[1] + deg)
    assert x == pytest.approx(100.0, abs=0.5)
    assert z == pytest.approx(0.0, abs=0.5)


def test_round_trip():
    p = Projector(*ORIGIN)
    lat, lon = 37.4765, 127.0544
    back = p.to_latlon(*p.to_local(lat, lon))
    assert back[0] == pytest.approx(lat, abs=1e-7)
    assert back[1] == pytest.approx(lon, abs=1e-7)


def test_array_transform_matches_scalar():
    import numpy as np
    p = Projector(*ORIGIN)
    a = np.array([[127.0544, 37.4765], [127.049, 37.475]])
    out = p.lonlat_array_to_local(a)
    x, z = p.to_local(37.4765, 127.0544)
    assert out[0][0] == pytest.approx(x) and out[0][1] == pytest.approx(z)
    back = p.local_array_to_lonlat(out)
    assert back[1][0] == pytest.approx(127.049) and back[1][1] == pytest.approx(37.475)
