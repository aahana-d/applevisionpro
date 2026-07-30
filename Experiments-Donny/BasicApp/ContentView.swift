//
//  ContentView.swift
//  iOS Tutorial
//
//  Created by Donny Weintz on 1/22/26.
//

import SwiftUI

struct ContentView: View {
    var body: some View {
        ZStack {
            Color(.gray)
                .ignoresSafeArea(edges: .all)
            
            VStack(alignment: .leading) {
                
                Image("cincinnati")
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .cornerRadius(10)
                    .padding(.bottom, 10)
                
                HStack {
                    Text("Cincinnati, OH")
                        .font(.system(size: 24, weight: .semibold))
                        .bold()
                        .padding(.trailing, 10)
                    
                    Image(systemName: "star.fill")
                    Image(systemName: "star.fill")
                    Image(systemName: "star.fill")
                    Image(systemName: "star.fill")
                    Image(systemName: "star.leadinghalf.filled")
                    
                    
                }
                
                Text("Come visit the Nati!!")
                    .padding(.top, 5)
            }
            
            .padding()
            .background() {
                Rectangle()
                    .foregroundStyle(.orange)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(radius: 15)
            }
            .padding()
        }
        
        // adding some comments here to see if changes
        // are saved across user accounts
        
    }
}

#Preview {
    ContentView()
}
