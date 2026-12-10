from shapely.geometry import LineString, Polygon

from build_course import map_context


def test_map_context_keeps_nearby_roads_and_school():
    route = LineString([(0, 0), (0, -100)])
    roads = [{"geometry": {"type": "LineString", "coordinates": [[-50, -50], [50, -50]]}, "properties": {"highway": "residential"}},
             {"geometry": {"type": "LineString", "coordinates": [[500, 0], [600, 0]]}, "properties": {"highway": "residential"}}]
    school = Polygon([(10, -10), (40, -10), (40, -40), (10, -40)])
    ctx = map_context(route, roads, school, "학교", radius=120.0)
    assert len(ctx["roads"]) == 1 and ctx["roads"][0]["w"] == 6.0
    assert ctx["landmarks"][0]["name"] == "학교" and len(ctx["landmarks"][0]["poly"]) >= 4
