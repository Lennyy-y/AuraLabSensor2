from app.services.normalize_service import canonicalize_component_id


def test_usb_dp_aliases(registry):
    assert canonicalize_component_id("USB_DP", registry) == "USB_DP"
    assert canonicalize_component_id("usb_dp", registry) == "USB_DP"
    assert canonicalize_component_id("USB DP", registry) == "USB_DP"


def test_gpio17_alias(registry):
    assert canonicalize_component_id("gpio17", registry) == "GPIO17"


def test_unknown_returns_none(registry):
    assert canonicalize_component_id("NOT_A_REAL_PART", registry) is None
