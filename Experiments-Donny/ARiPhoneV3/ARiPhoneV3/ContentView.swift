//
//  ContentView.swift
//  ARiPhoneV3
//
//  Created by Donny Weintz on 2/15/26.
//

import SwiftUI
import ARKit

struct ContentView: View {
    @State private var showARMode = false
    
    var body: some View {
        ZStack {
            // background gradient
            LinearGradient(gradient: Gradient(colors: [Color.black, Color.gray]), startPoint: .top, endPoint: .bottom)
                .edgesIgnoringSafeArea(.all)
            
            VStack(spacing: 30) {
                Spacer()
                
                VStack(spacing: 15) {
                    // cube icon
                    Image(systemName: "cube.transparent")
                        .font(.system(size: 80))
                        .foregroundColor(.purdueGold)
                    
                    // app title
                    Text("Object Finder")
                        .font(.largeTitle)
                        .fontWeight(.heavy)
                        .foregroundColor(.white)
                    
                    // sub headline
                    Text("Hold Still to Lock Detections")
                        .font(.subheadline)
                        .foregroundColor(.gray)
                    
                    // app body text
                    Text("This app is proof of concept to show that we can run models with ARKit. In this app, we converted a YOLOv8 PyTorch model trained on the COCO dataset into a CoreML model. To view your environment, tap the \"Start AR Session\" button. To detect and label objects, hold the phone in the direction of objects for 1-2 seconds.")
                        .font(.body)
                        .foregroundColor(.white)
                        .padding(.top, 20)
                        .padding(.leading, 35)
                        .padding(.trailing, 35)
                        .multilineTextAlignment(.center)
                        
                }
                
                Spacer()
                
                // button to toggle AR mode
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
                    .background(Color.purdueGold)
                    .foregroundColor(.black)
                    .cornerRadius(15)
                    .shadow(radius: 10)
                }
                .padding(.horizontal, 40)
                .padding(.bottom, 50)
            }
        }
        .fullScreenCover(isPresented: $showARMode) {
            ARScannerView(isPresented: $showARMode)
        }
    }
}

struct ARScannerView: View {
    @Binding var isPresented: Bool
    @StateObject private var arManager = ARManager()
    
    var body: some View {
        ZStack {
            // ensure view takes up entire screen (including notch)
            ARViewContainer(arManager: arManager)
                .edgesIgnoringSafeArea(.all)
            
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

// extend the color struct to get custom Purdue gold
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
