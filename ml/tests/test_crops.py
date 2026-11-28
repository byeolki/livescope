import io

import numpy as np
from PIL import Image

from livescope_ml.crops import REVIEW_SIZE, THUMB_SIZE, review_crop, thumbnail_jpeg, view_to_original, window_in_view


def test_window_centred_and_clamped_inside_the_view():
    assert window_in_view(0, 16) == (0, 0, 84, 84)  # corner patch: shifted inside
    assert window_in_view(255, 16) == (140, 140, 224, 224)
    assert window_in_view(8 * 16 + 8, 16) == (77, 77, 161, 161)  # centred on patch (8, 8): centre 119


def test_window_maps_into_the_centre_square_of_the_original():
    # 400x300 original: centre square is x 50..350, scale 300/224
    box = view_to_original((0, 0, 224, 224), 16, 400, 300)
    assert np.allclose(box, (50, 0, 350, 300))


def test_thumbnail_and_review_crop_sizes_and_red_box():
    image = Image.new("RGB", (640, 480), (40, 120, 40))
    jpeg = thumbnail_jpeg(image, 17, 16)
    assert jpeg[:2] == b"\xff\xd8" and Image.open(io.BytesIO(jpeg)).size == (THUMB_SIZE, THUMB_SIZE)
    crop = review_crop(image, 8 * 16 + 8, 16)
    assert crop.size == (REVIEW_SIZE, REVIEW_SIZE)
    pixels = np.asarray(crop)
    red = (pixels[..., 0] > 200) & (pixels[..., 1] < 60)
    assert red.any() and not red[:10].any()  # box drawn around the centre patch, not at the edge
