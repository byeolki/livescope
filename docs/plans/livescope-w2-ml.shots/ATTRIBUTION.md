# Attribution for the sample VLM grids

These three images are samples of the inputs the labelling model saw for one SAE feature (layer 11, feature 50,
labelled "headlight or taillight", confidence 0.8125). Every photo in them comes from the Open Images V7 validation
set (https://storage.googleapis.com/openimages/web/index.html) and is licensed under Creative Commons Attribution 2.0
(https://creativecommons.org/licenses/by/2.0/) by the author listed below.

**Changes:** the photos were cropped (a 6x6-patch window around one patch, or the centre square for the full-image
grid), resized (128 px crops, 256 px full images), arranged into grids, and annotated by LiveScope: a red box
around the active patch, a red outline of the active region in the full-image grid, and the numbers 1-16 in the
scoring grid. The grids were re-encoded as JPEG.

Google states for Open Images: "we make no representations or warranties regarding the license status of each
image and you should verify the license for each image yourself."

## label-grid.jpg

Ranks 1-12 of the feature, row-major (4 columns x 3 rows).

| # | Image ID | Author | Author URL | Original URL | Licence |
|-|-|-|-|-|-|
| 1 | fa920a2b61c01acf | mancbranch | https://www.flickr.com/people/50603062@N06/ | https://c8.staticflickr.com/9/8821/17065655890_0e1038b77f_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 2 | 38910f66f56e6277 | Brett Neilson | https://www.flickr.com/people/brettneilson/ | https://farm8.staticflickr.com/61/240558124_146f699918_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 3 | 1510b0afc490b025 | Rick W. Dryve | https://www.flickr.com/people/rwd-cars/ | https://farm6.staticflickr.com/5514/9843276805_63506b4349_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 4 | b6e55f97085c3732 | Riley | https://www.flickr.com/people/nzcarfreak/ | https://farm3.staticflickr.com/8242/8627437970_70aba8ec9d_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 5 | f7d8e88f3a0bcde2 | David Dolphin | https://www.flickr.com/people/tyrion92/ | https://farm3.staticflickr.com/179/435684260_e3d6d47237_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 6 | 6a60239ae1f2850f | Doug Wertman | https://www.flickr.com/people/nanoprobe67/ | https://c8.staticflickr.com/8/7118/7859430224_93e9ebd814_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 7 | 0404b2b471b90c34 | mancbranch | https://www.flickr.com/people/50603062@N06/ | https://farm5.staticflickr.com/8768/17276830985_cdf613894c_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 8 | cb8c75fc1c7ccf73 | Mark Morgan | https://www.flickr.com/people/markmorgantrinidad/ | https://farm4.staticflickr.com/3898/14840353962_3d438ea07a_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 9 | 724307be418b2ed2 | Mic | https://www.flickr.com/people/micsworld/ | https://farm3.staticflickr.com/8329/8385014732_5a488f9002_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 10 | b2803beaaf231e3e | mancbranch | https://www.flickr.com/people/50603062@N06/ | https://c7.staticflickr.com/4/3871/14350211118_a24d838334_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 11 | 3b7fb903a7cd2a32 | Dave Parker | https://www.flickr.com/people/daveparker/ | https://farm3.staticflickr.com/8087/8485251423_6d569aabce_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 12 | ca2fd51a86b250cd | Sam Beebe | https://www.flickr.com/people/sbeebe/ | https://c6.staticflickr.com/3/2903/13974480745_9f2a7c0d5d_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |

## full-image-grid.jpg

Ranks 1-4 of the feature as whole photos (2 x 2), active region outlined.

| # | Image ID | Author | Author URL | Original URL | Licence |
|-|-|-|-|-|-|
| 1 | fa920a2b61c01acf | mancbranch | https://www.flickr.com/people/50603062@N06/ | https://c8.staticflickr.com/9/8821/17065655890_0e1038b77f_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 2 | 38910f66f56e6277 | Brett Neilson | https://www.flickr.com/people/brettneilson/ | https://farm8.staticflickr.com/61/240558124_146f699918_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 3 | 1510b0afc490b025 | Rick W. Dryve | https://www.flickr.com/people/rwd-cars/ | https://farm6.staticflickr.com/5514/9843276805_63506b4349_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 4 | b6e55f97085c3732 | Riley | https://www.flickr.com/people/nzcarfreak/ | https://farm3.staticflickr.com/8242/8627437970_70aba8ec9d_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |

## scoring-grid.jpg

Trial 1 of the held-out scoring: cell number = row in this table (8 held-out positives, 4 hard negatives from other features, 4 easy negatives, shuffled).

| # | Image ID | Author | Author URL | Original URL | Licence |
|-|-|-|-|-|-|
| 1 | 6988f3ccbb9e861b | Steve Glover | https://www.flickr.com/people/sg2012/ | https://c4.staticflickr.com/8/7314/9939155984_947dc54a1c_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 2 | c62de2640f49c261 | Hungry Dudes | https://www.flickr.com/people/twohungrydudes/ | https://farm2.staticflickr.com/4071/5163589146_a7e3ce138e_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 3 | 1ba45cbad0da6136 | travelmag.com | https://www.flickr.com/people/113306963@N05/ | https://farm7.staticflickr.com/5347/13806793503_157ee096d3_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 4 | e865fb50fafbb374 | Kenoa Hyena | https://www.flickr.com/people/128229883@N06/ | https://farm5.staticflickr.com/3866/15202084980_608eb3cb64_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 5 | 45e8c0c716b0f9e2 | Ray Bouknight | https://www.flickr.com/people/raybouk/ | https://farm3.staticflickr.com/8355/8409527887_10e56b07f6_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 6 | ba67cd4669a926f5 | www.homejobsbymom.com | https://www.flickr.com/people/76588981@N02/ | https://farm6.staticflickr.com/7432/13927306300_22d03729c5_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 7 | 81574c970805e79e | Bill McChesney | https://www.flickr.com/people/bsabarnowl/ | https://c7.staticflickr.com/3/2722/4468192039_76a764f7a5_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 8 | d96c88c1749c5bb2 | priceman 141 | https://www.flickr.com/people/115310862@N04/ | https://farm3.staticflickr.com/337/19179634816_c35671f362_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 9 | 377c634f1ee0e59f | Mic | https://www.flickr.com/people/micsworld/ | https://c8.staticflickr.com/9/8680/15977751965_d7ab9175ec_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 10 | a172a54b59fb922a | McKay Savage | https://www.flickr.com/people/mckaysavage/ | https://c3.staticflickr.com/8/7406/9971827686_edf9136ef6_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 11 | 643c3cc1a4e85db2 | AGeekMom | https://www.flickr.com/people/wildtexas/ | https://farm3.staticflickr.com/3374/3312299017_49c26ea8cb_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 12 | f73e09e3ead21912 | TuRbO_J | https://www.flickr.com/people/30474136@N07/ | https://farm3.staticflickr.com/7799/17340944741_5bcc741c7b_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 13 | ad1fb7d1e485e07a | Sherrie Thai | https://www.flickr.com/people/shaireproductions/ | https://c3.staticflickr.com/4/3362/3546523088_b864b6f39b_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 14 | 8fd6531123aa5a4b | Francois Jordaan | https://www.flickr.com/people/fjordaan/ | https://c4.staticflickr.com/1/2/1921124_b6cb3bf6f6_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 15 | f48b78566ae1a535 | MI Javed | https://www.flickr.com/people/mijaved/ | https://farm6.staticflickr.com/3470/3998982100_d974a2f393_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
| 16 | 1963169138ed71b2 | Public Information Office | https://www.flickr.com/people/mariettaga/ | https://farm3.staticflickr.com/3886/15318041111_204ca15d6f_o.jpg | CC BY 2.0 (https://creativecommons.org/licenses/by/2.0/) |
