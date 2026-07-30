'''
Name: Donny Weintz
Date: 02/01/2026

This code converts a model into CoreML format, making it 
compatible for working with iOS/VisionOS. In this case, I am
converting one of our Ingredient Detection Models from last
semester.
'''

from ultralytics import YOLO

# load model
model_path = 'best_updated.pt'
model = YOLO(model_path)

# export to CoreML package
model.export(format='coreml', nms=True)