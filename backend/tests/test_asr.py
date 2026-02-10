"""Tests for ASR result parsing and filler word detection."""

from app.services.asr import parse_asr_result, FILLER_WORDS


class TestParseAsrResult:
    def test_basic_parsing(self):
        asr_result = {
            "result": {
                "sentences": [
                    {
                        "speaker_id": "0",
                        "text": "你好世界",
                        "words": [
                            {"text": "你好", "begin_time": 0, "end_time": 500},
                            {"text": "世界", "begin_time": 500, "end_time": 1000},
                        ],
                    }
                ]
            }
        }

        blocks = parse_asr_result(asr_result)

        assert len(blocks) == 2
        assert blocks[0]["text"] == "你好"
        assert blocks[0]["media_start"] == 0.0
        assert blocks[0]["media_end"] == 0.5
        assert blocks[0]["speaker_label"] == "speaker_0"
        assert blocks[1]["text"] == "世界"
        assert blocks[1]["media_start"] == 0.5
        assert blocks[1]["media_end"] == 1.0

    def test_filler_detection(self):
        asr_result = {
            "result": {
                "sentences": [
                    {
                        "speaker_id": "0",
                        "words": [
                            {"text": "呃", "begin_time": 0, "end_time": 300},
                            {"text": "你好", "begin_time": 300, "end_time": 800},
                            {"text": "那个", "begin_time": 800, "end_time": 1100},
                        ],
                    }
                ]
            }
        }

        blocks = parse_asr_result(asr_result)

        assert blocks[0]["is_filler"] is True   # 呃
        assert blocks[1]["is_filler"] is False   # 你好
        assert blocks[2]["is_filler"] is True    # 那个

    def test_sort_order_increments(self):
        asr_result = {
            "result": {
                "sentences": [
                    {
                        "speaker_id": "0",
                        "words": [
                            {"text": "A", "begin_time": 0, "end_time": 100},
                            {"text": "B", "begin_time": 100, "end_time": 200},
                        ],
                    },
                    {
                        "speaker_id": "1",
                        "words": [
                            {"text": "C", "begin_time": 200, "end_time": 300},
                        ],
                    },
                ]
            }
        }

        blocks = parse_asr_result(asr_result)

        assert blocks[0]["sort_order"] == 0
        assert blocks[1]["sort_order"] == 1
        assert blocks[2]["sort_order"] == 2

    def test_empty_words_skipped(self):
        asr_result = {
            "result": {
                "sentences": [
                    {
                        "speaker_id": "0",
                        "words": [
                            {"text": "", "begin_time": 0, "end_time": 100},
                            {"text": "  ", "begin_time": 100, "end_time": 200},
                            {"text": "有效", "begin_time": 200, "end_time": 300},
                        ],
                    }
                ]
            }
        }

        blocks = parse_asr_result(asr_result)

        assert len(blocks) == 1
        assert blocks[0]["text"] == "有效"


class TestFillerWords:
    def test_known_fillers(self):
        for word in ["呃", "嗯", "啊", "那个", "就是", "然后", "所以说", "这个"]:
            assert word in FILLER_WORDS

    def test_normal_words_not_fillers(self):
        for word in ["你好", "视频", "编辑", "导出"]:
            assert word not in FILLER_WORDS
