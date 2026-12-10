from build_course import sidewalk_of


def test_route_alley_gets_sidewalk():
    est = []
    side, w = sidewalk_of({"highway": "residential"}, est, "alley")
    assert side == "right" and w == 3.5
    assert est  # 추정값으로 기록


def test_service_road_has_no_sidewalk():
    assert sidewalk_of({"highway": "service"}, [], "svc") == ("none", 0.0)


def test_sidewalk_no_tag_respected():
    assert sidewalk_of({"highway": "residential", "sidewalk": "no"}, [], "x") == ("none", 0.0)
