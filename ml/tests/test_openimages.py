from livescope_ml.data.openimages import CC_BY_2, is_cc_by_2, read_image_info, read_subset_csv, seeded_subset, write_subset_csv

HEADER = "ImageID,Subset,OriginalURL,OriginalLandingURL,License,AuthorProfileURL,Author,Title,OriginalSize,OriginalMD5,Thumbnail300KURL,Rotation\n"


def fake_csv(path, n=40):
    lines = [HEADER]
    for i in range(n):
        licence = CC_BY_2 if i % 4 else "https://creativecommons.org/licenses/by-sa/2.0/"
        lines.append(f"img{i:04d},validation,https://farm.example/{i}.jpg,,{licence},https://flickr.example/u{i},"
                     f"Author {i},t,100,md5,,{90 if i == 5 else 0}\n")
    path.write_text("".join(lines))


def test_cc_by_filter_and_attribution(tmp_path):
    fake_csv(tmp_path / "info.csv")
    records = read_image_info(tmp_path / "info.csv")
    assert len(records) == 30 and all(r.license == CC_BY_2 for r in records)
    first = records[0].attribution()
    assert first == {"imageId": "img0001", "author": "Author 1", "authorUrl": "https://flickr.example/u1",
                     "originalUrl": "https://farm.example/1.jpg", "license": CC_BY_2}
    assert next(r for r in records if r.image_id == "img0005").rotation == 90


def test_seeded_subset_is_deterministic_and_disjoint(tmp_path):
    fake_csv(tmp_path / "info.csv")
    records = read_image_info(tmp_path / "info.csv")
    a = seeded_subset(records, seed=1, stats_count=20, causal_count=5)
    b = seeded_subset(records, seed=1, stats_count=20, causal_count=5)
    assert a == b and len(a.stats) == 20 and len(a.causal) == 5
    assert not {r.image_id for r in a.stats} & {r.image_id for r in a.causal}
    write_subset_csv(a, tmp_path / "subset.csv")
    assert read_subset_csv(tmp_path / "subset.csv") == a


def test_licence_matching_is_exact_up_to_scheme_and_slash():
    assert is_cc_by_2("http://creativecommons.org/licenses/by/2.0") and is_cc_by_2(CC_BY_2)
    assert not is_cc_by_2("https://creativecommons.org/licenses/by-sa/2.0/")
    assert not is_cc_by_2("https://creativecommons.org/licenses/by/4.0/")
