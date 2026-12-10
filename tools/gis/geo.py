"""WGS84 위경도 ↔ 게임 로컬 좌표(Godot x=동쪽 m, z=-북쪽 m, 원점=출발점)."""
import numpy as np
from pyproj import Transformer

CRS = "EPSG:32652"  # UTM 52N: 데이터 수집·면적 계산용 미터 좌표


def local_crs(lat: float, lon: float) -> str:
    """원점 중심 횡메르카토르. UTM은 이 지역에서 정북과 약 1.2° 틀어져 있어 게임 좌표엔 이걸 쓴다."""
    return f"+proj=tmerc +lat_0={lat} +lon_0={lon} +k=1 +x_0=0 +y_0=0 +ellps=WGS84 +units=m +no_defs"


class Projector:
    def __init__(self, origin_lat: float, origin_lon: float, crs: str | None = None):
        crs = crs or local_crs(origin_lat, origin_lon)
        self.crs = crs
        self._fwd = Transformer.from_crs("EPSG:4326", crs, always_xy=True)
        self._inv = Transformer.from_crs(crs, "EPSG:4326", always_xy=True)
        self.origin = (origin_lat, origin_lon)
        self._e0, self._n0 = self._fwd.transform(origin_lon, origin_lat)

    def utm_to_local(self, e: float, n: float) -> tuple[float, float]:
        return (e - self._e0, -(n - self._n0))

    def to_local(self, lat: float, lon: float) -> tuple[float, float]:
        e, n = self._fwd.transform(lon, lat)
        return self.utm_to_local(e, n)

    def to_latlon(self, x: float, z: float) -> tuple[float, float]:
        lon, lat = self._inv.transform(x + self._e0, -z + self._n0)
        return (lat, lon)

    def lonlat_array_to_local(self, a: np.ndarray) -> np.ndarray:
        """shapely.transform용: (N,2) [lon, lat] → [x, z]."""
        e, n = self._fwd.transform(a[:, 0], a[:, 1])
        return np.column_stack([np.asarray(e) - self._e0, -(np.asarray(n) - self._n0)])

    def local_array_to_lonlat(self, a: np.ndarray) -> np.ndarray:
        lon, lat = self._inv.transform(a[:, 0] + self._e0, -a[:, 1] + self._n0)
        return np.column_stack([lon, lat])
