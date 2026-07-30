//
//  ContentView.swift
//  War Card Game
//
//  Created by Donny Weintz on 1/22/26.
//

import SwiftUI

struct ContentView: View {
    @State var playerCard = "card2"
    @State var cpuCard = "card3"
    @State var playerScore = 0
    @State var cpuScore = 0
    
    var body: some View {
        ZStack {
            Color(red: 0.0, green: 0.5, blue: 0.0)
                .ignoresSafeArea()
            
            VStack(spacing: 40) {
                
                Image("logo")
                    .imageScale(.large)
                    .foregroundStyle(.tint)
                
                HStack(spacing: 40) {
                    Image(playerCard)
                    Image(cpuCard)
                }
                
                Button{
                    dealCards()
                } label: {
                    Image("button")
                }
                
                
                HStack(spacing: 40) {
                    VStack(spacing: 20){
                        Text("Player")
                            .font(.system(size: 24, weight: .semibold))
                        Text(String(playerScore))
                            .font(.system(size: 40, weight: .semibold))
                    }
                    VStack(spacing: 20){
                        Text("CPU")
                            .font(.system(size: 24, weight: .semibold))
                        Text(String(cpuScore))
                            .font(.system(size: 40, weight: .semibold))
                    }
                    
                }
                .foregroundColor(.white)
                
            }
            .padding()
        }
    }

    func dealCards() {
        // randomize card values
        var playerValue = Int.random(in: 2...14)
        var cpuValue = Int.random(in: 2...14)
        
        while playerValue == cpuValue {
            cpuValue = Int.random(in: 2...14)
        }
        
        // update card image
        playerCard = "card" + String(playerValue)
        cpuCard = "card" + String(cpuValue)
        
        // calculate the score
        if playerValue > cpuValue {
            playerScore += 1
        }
        else {
            cpuScore += 1
        }
    }
}

#Preview {
    ContentView()
}
