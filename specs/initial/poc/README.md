# Audio to Text Transcription with whisper-cpp

Lightweight command line tool to convert audio wav files to text.

```shell
brew install whisper-cpp ffmpeg
```

### Download the model
```shell
mkdir -p ~/code/huggingface/ggerganov
cd ~/code/huggingface/ggerganov

brew install git-lfs
git lfs install
sudo git lfs install --system

GIT_LFS_SKIP_SMUDGE=1 git clone https://huggingface.co/ggerganov/whisper.cpp whisper.cpp
cd whisper.cpp
git lfs pull --include="ggml-base.en.bin"
```

### How to use

Transcribe direct from the microphone.
```shell
whisper-stream -m ~/code/huggingface/ggerganov/whisper.cpp/ggml-base.en.bin -f "transcription-$(date +%Y%m%d-%H%M%S).txt"
```
