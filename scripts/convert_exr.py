import os
import sys

try:
    import cv2
    import numpy as np
    USING_CV2 = True
    print("Using OpenCV")
except ImportError:
    USING_CV2 = False
    print("OpenCV not found. Please install: pip install opencv-python-headless")
    sys.exit(1)

def convert_to_exr(input_path, output_path):
    print(f"Converting {input_path} -> {output_path}")
    
    # Read image (unchanged)
    # cv2.imread loads as BGR by default, and ignoring alpha if not told otherwise.
    # We need alpha.
    img = cv2.imread(input_path, cv2.IMREAD_UNCHANGED)
    
    if img is None:
        print(f"Failed to load {input_path}")
        return

    # Convert to float32
    if img.dtype == np.uint8:
        img = img.astype(np.float32) / 255.0
    elif img.dtype == np.uint16:
        img = img.astype(np.float32) / 65535.0

    # Write as EXR
    # cv2 supports writing .exr if compiled with OpenEXR support (usually yes in clean wheels)
    success = cv2.imwrite(output_path, img) 
    if not success:
         print(f"Failed to write {output_path}")
    else:
         print(f"Success: {output_path}")

def main():
    assets_dir = "/home/deep/projects/livecity/assets"
    
    files_to_convert = [
        "city_depth.png",
        "city_normal.png",
    ]
    
    for filename in files_to_convert:
        input_path = os.path.join(assets_dir, filename)
        output_filename = os.path.splitext(filename)[0] + ".exr"
        output_path = os.path.join(assets_dir, output_filename)
        
        if os.path.exists(input_path):
            try:
                convert_to_exr(input_path, output_path)
            except Exception as e:
                print(f"Error converting {filename}: {e}")
        else:
            print(f"File not found: {input_path}")

if __name__ == "__main__":
    main()
