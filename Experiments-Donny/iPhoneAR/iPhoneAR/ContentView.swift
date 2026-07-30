//
//  ContentView.swift
//  ARiPhone
//
//  Created by Donny Weintz on 1/31/26.
//

import SwiftUI
import ARKit

struct ContentView: View {
    @State private var showARMode = false
    
    var body: some View {
        ZStack {
            // background gradient
            LinearGradient(gradient: Gradient(colors: [Color.black, .purdueGold]), startPoint: .top, endPoint: .bottom)
                .edgesIgnoringSafeArea(.all)
            
            VStack(spacing: 30) {
                Spacer()
                
                VStack(spacing: 10) {
                    // camera icon
                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 90))
                        .foregroundColor(.purdueGold)
                    
                    // app title
                    Text("Food Finder")
                        .font(.largeTitle)
                        .fontWeight(.heavy)
                        .foregroundColor(.white)
                    
                    // sub headline
                    Text("Powered by YOLOv8 & ARKit")
                        .font(.subheadline)
                        .foregroundColor(.gray)
                    
                    // app body text
                    Text("This app is a proof of concept to show that we can run models with ARKit. In this app, we converted a YOLOv8 PyTorch model from into a CoreML model. This allows us to run real-time inference on iPhone. A similar strategy can be used to run models on Apple Vision Pro.")
                        .font(.body)
                        .foregroundColor(.white)
                        .padding(.top, 20)
                        .padding(.leading, 35)
                        .padding(.trailing, 35)
                }
                
                Spacer()
                
                // button to toggle to AR mode
                Button(action: {
                    showARMode = true
                }) {
                    HStack {
                        Image(systemName: "arkit")
                        Text("Start AR Session")
                            .fontWeight(.bold)
                    }
                    .font(.title2)
                    .padding()
                    .frame(maxWidth: .infinity)
                    .background(Color.black)
                    .foregroundColor(.white)
                    .cornerRadius(20)
                    .shadow(radius: 10)
                }
                .padding(.horizontal, 40)
                .padding(.bottom, 50)
            }
        }
        // this handles the transition to the AR Screen
        .fullScreenCover(isPresented: $showARMode) {
            ARScannerView(isPresented: $showARMode)
        }
    }
}

struct ARScannerView: View {
    @Binding var isPresented: Bool
    @StateObject private var arManager = ARManager()
    
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                // layer 1: the camera feed
                ARViewContainer(session: arManager.session)
                    .edgesIgnoringSafeArea(.all)
                
                // layer 2: the bounding boxes
                ForEach(arManager.detectedObjects) { object in
                    BoundingBox(object: object, screenSize: geometry.size)
                }
                
                // layer 3: The UI overlay (close button)
                VStack {
                    HStack {
                        Spacer()
                        
                        // the close button
                        Button(action: {
                            arManager.session.pause()
                            isPresented = false
                        }) {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 40))
                                .foregroundColor(.white)
                                .shadow(radius: 4)
                        }
                        .padding(.top, 50)
                        .padding(.trailing, 20)
                    }
                    
                    Spacer()
                }
            }
        }
    }
}

struct BoundingBox: View {
    let object: DetectedObject
    let screenSize: CGSize
    
    var body: some View {
        let width = object.boundingBox.width * screenSize.width
        let height = object.boundingBox.height * screenSize.height
        let x = object.boundingBox.minX * screenSize.width
        let y = (1 - object.boundingBox.maxY) * screenSize.height
        
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 4)
                .stroke(Color.green, lineWidth: 3)
            
            Text("\(object.label) \(Int(object.confidence * 100))%")
                .font(.caption)
                .bold()
                .padding(4)
                .background(Color.green)
                .foregroundColor(.black)
                .cornerRadius(4)
                .offset(y: -24)
        }
        .frame(width: width, height: height)
        .position(x: x + width / 2, y: y + height / 2)
    }
}

extension Color {
    static let purdueGold = Color(
        red: 207/255.0,
        green: 185/255.0,
        blue: 145/255.0
    )
}

#Preview {
    ContentView()
}
