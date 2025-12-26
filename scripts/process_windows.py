import cv2
import numpy as np
import random
import os

def process_windows():
    input_path = "assets/windows.png"
    output_data_path = "assets/windows_data.png"
    output_glow_path = "assets/windows_glow.png"

    if not os.path.exists(input_path):
        print(f"Error: {input_path} not found.")
        return

    # Load image with Alpha
    img = cv2.imread(input_path, cv2.IMREAD_UNCHANGED)
    if img is None:
        print("Failed to load image.")
        return

    # Extract Alpha channel (or create one if missing)
    if img.shape[2] == 4:
        alpha = img[:, :, 3]
    else:
        print("Image has no alpha channel, assuming black background is transparent.")
        gray = cv2.cvtColor(img, cv2.COLOR_BGR2GRAY)
        _, alpha = cv2.threshold(gray, 1, 255, cv2.THRESH_BINARY)

    # Threshold alpha to get binary mask
    _, binary_mask = cv2.threshold(alpha, 127, 255, cv2.THRESH_BINARY)

    # Connected Components
    # connectivity=8, ltype=CV_32S
    num_labels, labels, stats, centroids = cv2.connectedComponentsWithStats(binary_mask, connectivity=8)

    print(f"Found {num_labels - 1} windows.")

    # Create Data Texture (R=Seed, G=Offset, B=0, A=Mask)
    height, width = binary_mask.shape
    data_texture = np.zeros((height, width, 4), dtype=np.uint8)

    # background label is 0
    for i in range(1, num_labels):
        # Generate random attributes for this window
        seed = random.randint(0, 255)
        offset = random.randint(0, 255)
        
        # Create mask for this label
        component_mask = (labels == i)
        
        # Fill channels
        data_texture[component_mask, 0] = seed    # R: Seed
        data_texture[component_mask, 1] = offset  # G: Offset
        # A: Mask (Use original alpha for soft edges)
        # We need to map the component mask back to the original alpha values
        data_texture[component_mask, 3] = alpha[component_mask]

    cv2.imwrite(output_data_path, data_texture)
    print(f"Saved {output_data_path}")

    # Create Glow Texture
    # Blur the original alpha/mask
    # Use a large kernel for soft glow
    glow_texture = np.zeros((height, width, 4), dtype=np.uint8)
    
    # We want the glow color to be White for intensity, Shader applies color.
    # Or we can just use Alpha for glow intensity.
    # Let's write simple white + blurred alpha.
    
    blurred_alpha = cv2.GaussianBlur(binary_mask, (15, 15), 0)
    # Enhance glow?
    blurred_alpha = cv2.addWeighted(blurred_alpha, 1.5, blurred_alpha, 0, 0)
    
    glow_texture[:, :, 0] = 255
    glow_texture[:, :, 1] = 255
    glow_texture[:, :, 2] = 255
    glow_texture[:, :, 3] = blurred_alpha

    cv2.imwrite(output_glow_path, glow_texture)
    print(f"Saved {output_glow_path}")

if __name__ == "__main__":
    process_windows()
