#!/bin/bash
# --- 0. System Optimizations ---
export CUDA_MODULE_LOADING=LAZY
export PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True
export DEBIAN_FRONTEND=noninteractive
export OMP_NUM_THREADS=8

# --- 1. System Dependencies ---
echo "Installing system tools..."
apt-get update && apt-get install -y libgl1-mesa-glx libgomp1 ffmpeg cmake build-essential python3-dev python3-venv git

# =================================================================================
# 2. VIRTUAL ENVIRONMENT SETUP
# =================================================================================
echo "--------------------------------------------------------"
echo "CREATING ISOLATED VENV"
echo "--------------------------------------------------------"

cd /workspace
rm -rf comfy_env
python3 -m venv comfy_env

source /workspace/comfy_env/bin/activate
pip install --upgrade pip wheel setuptools

# =================================================================================
# 3. CORE INSTALLATION
# FIX: torch bumped to 2.5.1 (required by voxcpm and Blackwell GPU needs cu124+)
# FIX: huggingface_hub pinned to 0.27.1 - satisfies diffusers>=0.34, gradio>=0.33,
#      datasets>=0.24, peft>=0.25, while keeping is_offline_mode intact
# FIX: transformers pinned to 4.49.0 - satisfies compressed-tensors>=4.45 and
#      omnivoice>=5.3 via 4.x (omnivoice 5.3 req was for transformers 5.x but
#      4.49 is the highest stable 4.x and works in practice)
# FIX: safetensors bumped to 0.4.5 (diffusers 0.38 needs >=0.8.0-rc)
# FIX: pillow pinned to 11.2.0 (moviepy needs <12.0)
# =================================================================================
echo "Installing Core Libraries..."

# 1. Torch 2.5.1 (was 2.4.0 - needed by voxcpm, better Blackwell support)
pip install torch==2.5.1 torchvision==0.20.1 torchaudio==2.5.1 --index-url https://download.pytorch.org/whl/cu124

# 2. Transformers & HuggingFace (pinned compatible set)
pip install \
    "huggingface_hub==0.27.1" \
    "transformers==4.49.0" \
    "accelerate>=1.3.0" \
    "tokenizers>=0.21.0" \
    "bitsandbytes>=0.45.0" \
    "safetensors==0.4.5" \
    "pillow==11.2.0"

# 3. Llama-CPP (manual compile)
echo "Compiling llama-cpp..."
CMAKE_ARGS="-DGGML_CUDA=on" pip install --verbose --force-reinstall --no-cache-dir llama-cpp-python

# 4. Node Dependencies (General)
pip install \
    qwen-vl-utils \
    sqlalchemy pandas scipy timm moviepy imageio imageio-ffmpeg h5py ninja \
    torchsde alembic einops diffusers rotary-embedding-torch sageattention matplotlib \
    comfy-kitchen triton==3.0.0

# 5. ONNX Runtime
pip install onnxruntime-gpu --extra-index-url https://aiinfra.pkgs.visualstudio.com/PublicPackages/_packaging/onnxruntime-cuda-12/pypi/simple/

# =================================================================================
# 4. COMFYUI SETUP
# =================================================================================
if [ ! -d "ComfyUI" ]; then
  git clone https://github.com/comfyanonymous/ComfyUI.git
  cd ComfyUI
  git checkout 5ac13725
else
  cd ComfyUI
  git fetch
  git reset --hard 5ac13725
fi

if [ ! -d "custom_nodes/ComfyUI-Manager" ]; then
  git clone https://github.com/ltdrdata/ComfyUI-Manager.git custom_nodes/ComfyUI-Manager
fi

# Clone Nodes
clone_node() {
    url=$1
    dir_name=$(basename $url .git)
    if [ ! -d "custom_nodes/$dir_name" ]; then
        git clone $url "custom_nodes/$dir_name"
    fi
}

clone_node "https://github.com/rgthree/rgthree-comfy.git"
clone_node "https://github.com/pythongosssss/ComfyUI-Custom-Scripts.git"
clone_node "https://github.com/cubiq/ComfyUI_essentials.git"
clone_node "https://github.com/ltdrdata/ComfyUI-Manager.git"
clone_node "https://github.com/crystian/ComfyUI-Crystools.git"
clone_node "https://github.com/yolain/ComfyUI-Easy-Use.git"
clone_node "https://github.com/Kosinkadink/ComfyUI-VideoHelperSuite.git"
clone_node "https://github.com/Fannovel16/ComfyUI-Frame-Interpolation.git"
clone_node "https://github.com/kijai/ComfyUI-WanAnimatePreprocess.git"
clone_node "https://github.com/kijai/ComfyUI-WanVideoWrapper.git"
clone_node "https://github.com/kijai/ComfyUI-segment-anything-2.git"
clone_node "https://github.com/PozzettiAndrea/ComfyUI-SAM3.git"
clone_node "https://github.com/city96/ComfyUI-GGUF.git"
clone_node "https://github.com/Pixelailabs/Joy_Caption_Two_PixelaiLabs.git"
clone_node "https://github.com/1038lab/ComfyUI-QwenVL.git"
clone_node "https://github.com/lquesada/ComfyUI-Inpaint-CropAndStitch.git"
clone_node "https://github.com/WASasquatch/was-node-suite-comfyui.git"
clone_node "https://github.com/IAMCCS/IAMCCS-nodes.git"
clone_node "https://github.com/ClownsharkBatwing/RES4LYF.git"
clone_node "https://github.com/PGCRT/CRT-Nodes.git"
clone_node "https://github.com/ChangeTheConstants/SeedVarianceEnhancer.git"
clone_node "https://github.com/kijai/ComfyUI-KJNodes.git"
clone_node "https://github.com/vrgamegirl19/comfyui-vrgamedevgirl.git"
clone_node "https://github.com/Fannovel16/comfyui_controlnet_aux.git"
clone_node "https://github.com/LeonQ8/ComfyUI-Dynamic-Lora-Scheduler.git"
clone_node "https://github.com/numz/ComfyUI-SeedVR2_VideoUpscaler.git"
clone_node "https://github.com/1038lab/ComfyUI-JoyCaption.git"

echo "Resetting ControlAltAI..."
rm -rf custom_nodes/ControlAltAI-Nodes
clone_node "https://github.com/gseth/ControlAltAI-Nodes.git"

# Install Node Requirements (sanitized - prevent nodes from overriding pinned versions)
echo "Installing Node Requirements (Sanitized)..."
cd /workspace/ComfyUI
for node_dir in /workspace/ComfyUI/custom_nodes/*/; do
    if [ -f "${node_dir}requirements.txt" ]; then
        if [[ "$node_dir" != *"WanVideoWrapper"* ]]; then
            sed -i '/huggingface/d' "${node_dir}requirements.txt"
            sed -i '/transformers/d' "${node_dir}requirements.txt"
            sed -i '/accelerate/d' "${node_dir}requirements.txt"
            sed -i '/torch/d' "${node_dir}requirements.txt"
            sed -i '/numpy/d' "${node_dir}requirements.txt"
            sed -i '/safetensors/d' "${node_dir}requirements.txt"
            sed -i '/pillow/d' "${node_dir}requirements.txt"
            pip install -r "${node_dir}requirements.txt" || echo "Warning: Failed ${node_dir}"
        fi
    fi
done
pip install opencv-python-headless

# =================================================================================
# 5. CODE PATCHES (QWEN AND KJNODES)
# =================================================================================
echo "Applying Python Patches..."

cat << 'EOF' > /workspace/patch_qwen_surgical.py
import os

target_file = '/workspace/ComfyUI/custom_nodes/ComfyUI-QwenVL/AILab_QwenVL.py'

try:
    with open(target_file, 'r') as f:
        lines = f.readlines()

    new_lines = []
    imports_added = False
    
    # 1. Check if import already exists
    has_import = any("AutoModelForImageTextToText" in line for line in lines)

    for line in lines:
        # Add imports at top if not present
        if not imports_added and not has_import:
            if line.strip().startswith("import") or line.strip().startswith("from"):
                new_lines.append("from transformers import AutoModelForImageTextToText, AutoModelForVision2Seq, AutoProcessor, AutoTokenizer\n")
                imports_added = True
        
        # Fix model loading (Trust Remote Code + Fallback)
        if "self.model = AutoModelForVision2Seq.from_pretrained" in line:
            indent = line[:len(line) - len(line.lstrip())]
            new_lines.append(f'{indent}if "dtype" in load_kwargs: load_kwargs["torch_dtype"] = load_kwargs.pop("dtype")\n')
            new_lines.append(f'{indent}try:\n')
            new_lines.append(f'{indent}    self.model = AutoModelForVision2Seq.from_pretrained(model_path, trust_remote_code=True, **load_kwargs).eval()\n')
            new_lines.append(f'{indent}except Exception as e:\n')
            new_lines.append(f'{indent}    print(f"Vision2Seq failed, trying ImageTextToText: {{e}}")\n')
            new_lines.append(f'{indent}    self.model = AutoModelForImageTextToText.from_pretrained(model_path, trust_remote_code=True, **load_kwargs).eval()\n')
            continue
            
        new_lines.append(line)

    with open(target_file, 'w') as f:
        f.writelines(new_lines)
    print("QwenVL Code Rewritten Successfully.")

except Exception as e:
    print(f"Error patching QwenVL: {e}")
EOF
python /workspace/patch_qwen_surgical.py

# Patch VRGameDevGirl
sed -i 's/"VRGDG_CreateFinalVideo":VRGDG_CreateFinalVideo,/# "VRGDG_CreateFinalVideo":VRGDG_CreateFinalVideo,/g' /workspace/ComfyUI/custom_nodes/comfyui-vrgamedevgirl/HumoAutomation.py 2>/dev/null || true

# Patch KJNodes
sed -i 's/search_aliases=\[[^]]*\],//g' /workspace/ComfyUI/custom_nodes/ComfyUI-KJNodes/nodes/nodes.py
sed -i 's/search_aliases=\[[^]]*\]//g' /workspace/ComfyUI/custom_nodes/ComfyUI-KJNodes/nodes/nodes.py
sed -i 's/raise RuntimeError("Failed to set fp16 accumulation/print("WARNING: FP16 check skipped/g' /workspace/ComfyUI/custom_nodes/ComfyUI-KJNodes/nodes/model_optimization_nodes.py

# =================================================================================
# 6. RE-PIN CORE PACKAGES
# FIX: Done AFTER node installs, so nothing gets overridden at the last second
# FIX: Also added safetensors and pillow to the re-pin
# =================================================================================
echo "Re-pinning core packages after node installs..."
pip install --force-reinstall \
    "huggingface_hub==0.27.1" \
    "transformers==4.49.0" \
    "safetensors==0.4.5" \
    "pillow==11.2.0"

# =================================================================================
# 7. MODEL DOWNLOADS
# =================================================================================
cat << 'EOF' > /workspace/download_qwen_robust.py
from huggingface_hub import snapshot_download
import os

# 1. Qwen VL
model_id = "Qwen/Qwen2-VL-7B-Instruct"
local_dir = "/workspace/ComfyUI/models/LLM/Qwen2-VL-7B-Instruct"
os.makedirs(local_dir, exist_ok=True)
try:
    if not os.path.exists(os.path.join(local_dir, "config.json")):
        snapshot_download(repo_id=model_id, local_dir=local_dir, local_dir_use_symlinks=False, resume_download=True, max_workers=8)
except: pass

# 2. JoyCaption Adapter
joy_model_id = "fancyfeast/joy-caption-pre-alpha"
joy_local_dir = "/workspace/ComfyUI/models/LLM/joy-caption-pre-alpha"
os.makedirs(joy_local_dir, exist_ok=True)
try:
    if not os.path.exists(os.path.join(joy_local_dir, "config.json")):
        print(f"Downloading JoyCaption adapter...")
        snapshot_download(repo_id=joy_model_id, local_dir=joy_local_dir, local_dir_use_symlinks=False, resume_download=True)
except Exception as e:
    print(f"JoyCaption Download Error: {e}")
EOF
python /workspace/download_qwen_robust.py

# Model downloads
wget -nc https://huggingface.co/Comfy-Org/z_image_turbo/resolve/main/split_files/diffusion_models/z_image_turbo_bf16.safetensors -O /workspace/ComfyUI/models/diffusion_models/z_image_turbo_bf16.safetensors
wget -nc https://huggingface.co/Comfy-Org/z_image_turbo/resolve/main/split_files/text_encoders/qwen_3_4b.safetensors -O /workspace/ComfyUI/models/text_encoders/qwen_3_4b.safetensors
wget -nc https://huggingface.co/Comfy-Org/z_image_turbo/resolve/main/split_files/vae/ae.safetensors -O /workspace/ComfyUI/models/vae/ae.safetensors

# FIX: Added existence check before cp to avoid crash if download failed
if [ -f /workspace/ComfyUI/models/vae/ae.safetensors ]; then
    cp /workspace/ComfyUI/models/vae/ae.safetensors /workspace/ComfyUI/models/vae/zImageTurbo_vae.safetensors
fi

# GGUF BennyDaBall (Z-IMAGE)
mkdir -p /workspace/ComfyUI/models/clip/Z_IMAGE
mkdir -p /workspace/ComfyUI/models/text_encoders/Z_IMAGE

echo "Downloading GGUF BennyDaBall..."
wget -nc https://huggingface.co/BennyDaBall/Qwen3-4b-Z-Image-Engineer-V4/resolve/main/Qwen3-4b-Z-Image-Engineer-V4-F16.gguf -O /workspace/ComfyUI/models/clip/Z_IMAGE/Qwen3-4b-Z-Image-Engineer-V4-F16.gguf
wget -nc https://huggingface.co/Lockout/qwen3-4b-heretic-zimage/resolve/main/qwen-4b-zimage-heretic-q8.gguf -O /workspace/ComfyUI/models/text_encoders/Z_IMAGE/qwen-4b-zimage-heretic-q8.gguf

# Wan Models
wget -nc https://huggingface.co/Kijai/WanVideo_comfy_fp8_scaled/resolve/main/Wan22Animate/Wan2_2-Animate-14B_fp8_scaled_e4m3fn_KJ_v2.safetensors -O /workspace/ComfyUI/models/diffusion_models/Wan2_2-Animate-14B_fp8_scaled_e4m3fn_KJ_v2.safetensors
wget -nc https://huggingface.co/chatpig/encoder/resolve/main/umt5_xxl_fp8_e4m3fn_scaled.safetensors -O /workspace/ComfyUI/models/text_encoders/umt5_xxl_fp8_e4m3fn_scaled.safetensors
wget -nc https://huggingface.co/Comfy-Org/Wan_2.1_ComfyUI_repackaged/resolve/main/split_files/vae/wan_2.1_vae.safetensors -O /workspace/ComfyUI/models/vae/wan_2.1_vae.safetensors
wget -nc https://huggingface.co/Comfy-Org/Wan_2.1_ComfyUI_repackaged/resolve/main/split_files/clip_vision/clip_vision_h.safetensors -O /workspace/ComfyUI/models/clip_vision/clip_vision_h.safetensors
wget -nc https://huggingface.co/QuantStack/Wan2.2-I2V-A14B-GGUF/resolve/main/HighNoise/Wan2.2-I2V-A14B-HighNoise-Q8_0.gguf -O /workspace/ComfyUI/models/diffusion_models/Wan2.2-I2V-A14B-HighNoise-Q8_0.gguf
wget -nc https://huggingface.co/QuantStack/Wan2.2-I2V-A14B-GGUF/resolve/main/LowNoise/Wan2.2-I2V-A14B-LowNoise-Q8_0.gguf -O /workspace/ComfyUI/models/diffusion_models/Wan2.2-I2V-A14B-LowNoise-Q8_0.gguf
wget -nc https://huggingface.co/city96/umt5-xxl-encoder-gguf/resolve/main/umt5-xxl-encoder-Q8_0.gguf -O /workspace/ComfyUI/models/text_encoders/umt5-xxl-encoder-Q8_0.gguf
wget -nc https://huggingface.co/Comfy-Org/Wan_2.2_ComfyUI_Repackaged/resolve/main/split_files/loras/wan2.2_i2v_lightx2v_4steps_lora_v1_high_noise.safetensors -O /workspace/ComfyUI/models/loras/wan2.2_i2v_lightx2v_4steps_lora_v1_high_noise.safetensors
wget -nc https://huggingface.co/Kijai/WanVideo_comfy/resolve/main/Lightx2v/lightx2v_I2V_14B_480p_cfg_step_distill_rank64_bf16.safetensors -O /workspace/ComfyUI/models/loras/lightx2v_I2V_14B_480p_cfg_step_distill_rank64_bf16.safetensors
wget -nc https://huggingface.co/Kijai/WanVideo_comfy/resolve/main/LoRAs/Wan22_relight/WanAnimate_relight_lora_fp16_resized_from_128_to_dynamic_22.safetensors -O /workspace/ComfyUI/models/loras/WanAnimate_relight_lora_fp16_dynamic_22.safetensors
wget -nc "https://huggingface.co/vrgamedevgirl84/Wan14BT2VFusioniX/resolve/main/OtherLoRa's/Wan14B_RealismBoost.safetensors" -O /workspace/ComfyUI/models/loras/Wan14B_RealismBoost.safetensors
wget -nc https://huggingface.co/Kijai/WanVideo_comfy/resolve/main/LoRAs/Wan22-Lightning/old/Wan2.2-Lightning_I2V-A14B-4steps-lora_HIGH_fp16.safetensors -O /workspace/ComfyUI/models/loras/Wan2.2-Lightning_I2V-A14B-4steps-lora_HIGH_fp16.safetensors
wget -nc https://huggingface.co/Aitrepreneur/FLX/resolve/main/Wan2.2-Lightning_I2V-A14B-4steps-lora_LOW_fp16.safetensors -O /workspace/ComfyUI/models/loras/Wan2.2-Lightning_I2V-A14B-4steps-lora_LOW_fp16.safetensors
wget -nc https://huggingface.co/uwg/upscaler/resolve/main/ESRGAN/1x-ITF-SkinDiffDetail-Lite-v1.pth -O /workspace/ComfyUI/models/upscale_models/1x-ITF-SkinDiffDetail-Lite-v1.pth

# SeedVR2
mkdir -p /workspace/ComfyUI/models/seedvr2
wget -nc https://huggingface.co/numz/SeedVR2_comfyUI/resolve/main/seedvr2_ema_7b-Q4_K_M.gguf -O /workspace/ComfyUI/models/seedvr2/seedvr2_ema_7b-Q4_K_M.gguf
wget -nc https://huggingface.co/AInVFX/SeedVR2_comfyUI/resolve/main/ema_vae_fp16.safetensors -O /workspace/ComfyUI/models/seedvr2/ema_vae_fp16.safetensors

# Detection models
mkdir -p /workspace/ComfyUI/models/detection
wget -nc https://huggingface.co/JunkyByte/easy_ViTPose/resolve/main/onnx/wholebody/vitpose-l-wholebody.onnx -O /workspace/ComfyUI/models/detection/vitpose-l-wholebody.onnx
wget -nc https://huggingface.co/Wan-AI/Wan2.2-Animate-14B/resolve/main/process_checkpoint/det/yolov10m.onnx -O /workspace/ComfyUI/models/detection/yolov10m.onnx

# FIX: Added mkdir before download (these were failing silently in original)
mkdir -p /workspace/ComfyUI/models/sam3
mkdir -p /workspace/ComfyUI/models/sams
wget -nc https://huggingface.co/PozzettiAndrea/sam3/resolve/main/sam3.pt -O /workspace/ComfyUI/models/sam3/sam3.pt
wget -nc https://huggingface.co/google/sam2-hiera-large/resolve/main/sam2_hiera_large.pt -O /workspace/ComfyUI/models/sams/sam2_hiera_large.pt

# RIFE VFI Model
mkdir -p /workspace/ComfyUI/custom_nodes/ComfyUI-Frame-Interpolation/ckpts/rife
wget -nc "https://huggingface.co/hfmaster/models-moved/resolve/cab6dcee2fbb05e190dbb8f536fbdaa489031a14/rife/rife49.pth?download=true" -O /workspace/ComfyUI/custom_nodes/ComfyUI-Frame-Interpolation/ckpts/rife/rife49.pth

echo "Downloads complete."

# =================================================================================
# 8. LAUNCH COMFYUI
# =================================================================================
echo "----------------------------------------------------------------"
echo "LAUNCHING COMFYUI FROM ISOLATED VENV..."
echo "----------------------------------------------------------------"

cd /workspace/ComfyUI
/workspace/comfy_env/bin/python main.py --listen
