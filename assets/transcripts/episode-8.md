Hi.

Hey, it's good to be here.

Let's start with Tachyon. What's Tachyon?

Tachyon is Zcash's next shielded pool. So we've been building it for about a year now. And the goal is to use some cutting edge cryptography, specifically recursive proofs, to solve some scalability challenges that Zcash has currently with its private transactions.

The main thing that we're trying to do is just allow for higher TPS. Right now if you send a shielded payment in Zcash, it's about, let's say on average, about seven kilobyte proofs that you have to, zk-SNARK proofs, and you have to put in your transaction and broadcast. We're trying to make it so that those proofs can be stripped out of transactions and the transactions can still appear in the blocks and be validated like normal by substituting them with aggregate transactions, and so we can put more transactions in the blocks.

So does that mean that you're basically trying to compress... Essentially ZK proof is compressing a transaction into this proof, and now we're trying to compress each of these proofs again in another larger proof?

Right, so there's a couple layers to it. There's the first layer, is that right now in Zcash, if you send a transaction with... It depends on how many things you're doing in your transaction, often it's not in your control, but it can vary in size. The first thing that we're doing is we're making it so your transactions, the proofs that you're putting in them, are actually the same no matter what you're doing in your transaction. So it's a fixed size.

The second thing is that when your transaction is being mined, the proofs are being verified by other proofs, and those proofs are being placed in the blocks. And so the proofs you're putting in your transaction could be removed.

Right. So in the long run then, what does the Zcash chain then become? Because my understanding is, for example, memos are then moving off chain. What does that look like? What actually remains on chain and what then goes off chain?

So the main thing that remains on chain that matters is these objects that we still have today, are called nullifiers, run events, and those are used for state transitions for the nodes. So the nodes have to read those, process them, and then after a certain amount of time they can throw them away. The rest of the content of the transaction is also prunable, and so the only utility of it is to be able to read back from the blockchain and recover your funds. There's nothing else that's left of any use to it.

Got it. So the Zcash blockchain just essentially becomes these nullifiers, commitments, and then on the off-chain layer basically we'll have these archival nodes, I'm assuming, where when you want to recover a wallet that's been there for a while, you call that node essentially and they feed you the necessary data?

Right, like a rough analogy, yeah. So it depends on how the wallet works, but generally what we anticipate will be the case is that you're gonna have these servers that use this fancy cryptography, PIR and stuff, that you can ask for assistance in querying what's actually on the chain by these archival nodes. And yeah, for the roster.

Right. So, and then these archival nodes, will they look like...

So the work we do with Tachyon is on enabling the protocol more broadly to be able to support high TPS transactions, because with Tachyon we're removing bottlenecks from the cryptography. So it becomes the same problem at the chain level as every other blockchain has to deal with, for, you know, what does Solana deal with right now, how big their blocks are and their state growth and all these other problems. So we want to at the very least have the same problem that they're having.

And assuming that we can address the problem in the same way or a better way, ideally, totally not my wheelhouse what we do with that, and there's some amazing people working on Zcash, are convinced that we can pull it off. What I want to make sure is that the cryptography underneath it is not the blocker. Yeah, it's not the bottleneck.

Okay, that makes sense. And then, so coming back then to Tachyon, what is oblivious sync?

Oblivious sync is a slightly overcomplicated way of describing one of these archival nodes. I think that what it's turned into in Tachyon is it's turned into a server that just answers very simple queries about a portion of the blockchain, and these services are not trusted at all.

So the client in Tachyon, the wallet, will ask the server, hey, I have money, or I might have money that existed on chain at this time, and I need you to prove or help me prove that I didn't spend it. And it can send back a very short certification of that as a fact, that you didn't do that, without learning anything about your transactions. Right, not learning anything about your transaction history. That's the only utility they serve.

Yeah. And that's done using PIR, right?

So you don't need PIR for it. That's the awesome thing about the oblivious sync stuff, is that your questions, your queries in PIR, are usually, obviously, you don't want the server knowing that you're asking about a certain key or something like that. But with oblivious sync, the key you're asking for the service is not linkable to anything else you're doing.

So you're asking the service to help you prove that you haven't spent your funds, but you're doing so by questioning it in a way it fundamentally doesn't learn anything about your wallet in the first place. So you don't need heavy cryptography like PIR.

So where does the PIR come into play?

PIR comes into play for the payment protocol, for example, learning when there are payments on chain you want to be able to find out occurred without having to read the blockchain yourself. Right now all the wallets in Zcash scan the entire blockchain to find payments that we've received. With PIR you ask the service for payments that are tagged in a certain way, for example.

And obviously, you don't want the service to know the tag you're looking for, because that's the transaction you're looking for. That's where PIR comes in handy. And it solves that problem by literally giving you the answer without the service actually learning the transaction.

So what is a payment protocol then? Is that separate from the chain?

Right. So there's a decoupling happening with this protocol, with Tachyon, where Tachyon is a shielded protocol. So it dictates all this cryptographic stuff that has to do with custody, authorization of moving funds around, things like that, the zero-knowledge proofs and all that. That gets decoupled from the part of the protocol that communicates between wallets information about payments.

So how do I get a memo to my recipient? How do I let my recipient know they've been paid, so that they can spend the money that I paid them, privately? That is its own question, and there's actually many different ways to do a payment protocol in different situations.

So the archival node system is one payment protocol, that is an example of a payment protocol?

A system, a technique that could be used by several different payment protocols. Yeah, quite right.

Yeah, that makes sense. Is Tachyon sort of the first iteration of other upgrades, or is it the end state?

Yeah, no, Tachyon is really exciting because it does a lot of different things. So the one thing it's doing is it's decoupling these protocols from each other, so that we can have different payment protocols running on the same shielded protocol. That's really important. We should always design our shielded pools like this in the future.

The other thing it's doing is it's solving the state growth problem, and is solving it in a way that doesn't require any crazy cryptography at all. So in the future, when we want to move to post-quantum zero-knowledge proving scheme, like for soundness reasons, we can do that by just substituting the SNARK and then the underlying cryptographic primitives without changing the architecture at all.

And so Tachyon is basically testing out this architecture and showing that it can scale, and giving us that opportunity to get some field experience with it, so that we can actually just hot swap in components that are post-quantum, and we can understand exactly what the performance trade-offs are and things like that. So it eases us into that realm.

The other thing it's doing at the same time is it's reverse compatible with a lot of the cryptography. So our hardware wallets and things like that all use the same cryptography, and it's a little bit easier to deal with the upgrade.

Right. So there will be a post-quantum Tachyon 2.0 upgrade at some point that focused just on the quantum part, or will there also be additional scalability upgrades that you're looking at? Because right now, if you're removing everything except nullifiers and commitments, how much further can it get with just the raw cryptography?

With Tachyon you can't really get much further. If you're looking just for scale improvements for private payments, there's nothing else to optimize. That's the thing about Tachyon, is it's actually fixing the only thing that's asymptotically out of control, which is this nullifier set that's growing.

Once that's fixed, there's nothing else that you can do, except adding possibly programmability of some sort into the core protocol to enable L2-based things or something like that. Those would be the only scalability improvements you could make, which possibly we want to do that. But in terms of the actual on-chain shielded transactions, there's nothing else to optimize after that.

You're just talking about pure security. We might want to switch from one zero-knowledge proving scheme to a different one. You could argue, oh, you know, there's lattice-based SNARKs or whatever, let's switch to that because they're a little bit smaller and it increases our TPS or whatever. That's its own question, security and performance in that sense. But in terms of an architecture, Tachyon is... There's nothing else to take Zerocash any further.

Yeah. But then where do the gains then come from? Because my understanding is that Tachyon is about two orders of magnitude more scalability. Where do then the additional gains come from to get you 50,000 transactions per second?

So the sense in which Tachyon is two orders of magnitude better, it's hard to actually... It's not linear like that, because Tachyon's tackling this state growth problem, which isn't comparable like that. When we say that Tachyon will enable, let's say, 150 TPS or something like that on the base chain as it is today, is because of those artificial limits today that we have.

Base chain, we can increase block sizes and make them more frequent easily in a post-Tachyon world, just by optimizing it to death, basically. All of the capacity increases happen post-Tachyon, or it's not going to be due to Tachyon. Tachyon is just getting out of the way of the ones that we actually need on the chain.

Right, right. Yeah, so Tachyon is just really optimizing all the cryptographies, which just becomes essentially an engineering problem.

Yes, exactly.

Where does Zakura then fit into this? Is it a good analogy that, you know, Tachyon's sort of tackling the size of the transaction, the cryptography, then Zakura is about how to communicate that transaction as fast as possible?

Yeah, Zakura is essentially the solution to the engineering problem, right? So every single problem that we have with the P2P network, with the consensus protocol, in terms of just building consensus around changes, all of the things that prevent us from making changes to the actual consensus protocol that I worried about doing, we're getting Zakura to actually fix those problems, make it practical.

Just like we did with the rugs and the block intervals by three times. That was only possible really because of a bunch of optimizations that took place in the node implementation, because there are just tons of holes and attacks and denial of service vectors and all sorts of just random stuff. Already reducing the block times increases orphan rates, for example, on the network. So we have to make it as good as possible. We have to solve all these engineering problems no matter what we do with the consensus.

Yeah, that makes sense. And then what is the endgame for Zakura? What will Zakura look like in, you know, a few years? Are we still in the traditional blockchain paradigm where you're just running your node and, you know, it's sort of doing its thing, or build different nodes and different... What will that all look like?

I'm hoping that in the future we have a diversity of node software running on a diversity of platforms, to increase the chance that we identify consensus halts and things like that. My goal definitely isn't to look two years from now and see what does Zakura itself look like. It's what does Zcash look like in two years, and how can Zakura cause Zcash to look like that. That's the goal. If Zakura can pull it off or help enable it, perfect. It's a means to an end. Yeah, for me, really.

Yeah, that makes sense.

So all the scalability improvements, all the, for example, using it as a testing ground and a staging ground for all the work that we're doing with Tachyon, being able to very aggressively do architectural changes to the P2P stack and things like that, in line with the research and development that we're doing for the scalability upgrades, is fantastic. We wouldn't be able to have the agility that we have in addressing scalability problems, security problems, you know, things like resisting quantum computers and AI advances and things like that.

We need to have node software that we can hammer on right now and get things moving quickly. And so that's why I think, yeah, that's my hope, that Zakura is just enabling a really awesome future for Zcash, and that we're not really just trying to make Zakura super awesome on its own.

Yeah, yeah, yeah. So then moving back to quantum, what is the current state of quantum, and where are we getting at with quantum? Because my understanding is that right now we have quantum recoverability, with Tachyon 1.0, basically, we'll have post-quantum privacy, but then there's still post-quantum soundness. Is that correct?

Yes, that's right. So we think of this in terms of layers. The most pressing need is post-quantum privacy, because all of the payments are ending up on chain forever. So we absolutely need to defend against that problem because the retroactive harvest-now-decrypt-later kind of attacks. So privacy is important. That's being addressed.

And for that privacy, that's not retroactive, right? So you would need to move this new pool for that to start being the case.

Right, exactly.

Got it.

To be totally clear, though, our current system does have very strong post-quantum privacy guarantees in some situations. So, for example, today in Zcash, the entire transaction graph is opaque, even to a quantum adversary. We're not worried about any problems with that. What we are worried about is decryption of the ciphertext by adversaries who have access to your address.

Right, so if you publish your address online, you're probably at risk.

Right, yeah. So if you keep your address to yourself and your counterparties, that's different. But yeah, if you publish your address online, then it has a key inside of it, and the quantum attacker is attacking that key. And so they're extracting from that key a viewing key, or effectively what they will end up being a spend authority key. And they're being able to see your transaction and stuff like that.

So we have pretty good privacy guarantees right now. However, with total post-quantum privacy, using ML-KEMs and using your own kind of key schedule that you have between you and your counterparties, if you do that, it's totally private on-chain.

The sort of medium-term challenge for the protocol is the concern about if quantum computers show up, or some other advance, like ECDLP breaks or something like that, how do we react to it? Well, in Bitcoin, for a lot of people who have Bitcoin funds, there's nothing they can do because their public keys are on the chain. So they'll have their funds stolen by a quantum attacker.

In our system, we would like the ability to be able to switch it so that everyone has to pay the cost of using the expensive cryptography, but the quantum attackers can't retroactively claim to have owned the money. Which is something you can't do in Bitcoin entirely. The only way you can approximate it in Bitcoin is by essentially sending money to yourself in a fresh address, which basically hides your public key behind a hash. And then you hope that in the future they'll add some kind of mechanism to make it so you can spend your money safely that way. We have that built in now, in Zcash, which is effectively quantum recoverability.

But is that just on the shielded pool, or is that also on the transparent side? Because a lot of the efforts, it seems, on the quantum part seem to be on the shielded pool side. But in the end, the majority of the supply is still in the transparent pool. How does that then work?

So we can absolutely make all the transparent funds quantum recoverable, in a sense, because we can use a recovery protocol that, from your seed phrase, for example, you're able to demonstrate knowledge of the key. So even though a quantum attacker can get the key from your transparent addresses, leak the public key, one of your payments or something like that, they can't obtain your seed phrase. So it's quantum recoverable that way.

So right now we have quantum recoverable transparent transactions. I think that we can absolutely deploy very soon post-quantum signing for making transactions resilient to quantum computers as well. So we're kind of discussing and debating exactly how that would work. But it's totally possible to add that to the protocol. For example, a different opcode or something like that for doing quantum-safe transactions.

Then fair to say that with Tachyon, we're essentially setting all the foundations in place to give us the necessary time to be able to get to the right post-quantum cryptography. But if needed, we can always turn that switch on very, very fast.

Yeah, so I guess it's a trade-off in terms of how do you want to get to the destination. So we know that quantum computers are going to show up eventually. There's some debate about how soon it is. Some people are really pessimistic, some people are... We also know that we need to scale the protocol.

And so we can take steps now that basically make it impossible to scale a protocol, but absolutely we'll defend ourselves for quantum adversaries. That might be a bit premature and also kind of wasteful, especially since the cryptography is evolving so rapidly, in two ways. One, the cryptography is getting better, so we'll have better options later on as we get closer to Q-Day. And then two, a lot of the post-quantum schemes are getting broken too.

So, this is according to our plans, we'll be in a better spot to react closer to when quantum computers are actually starting to really become a reality, versus people panicking. In the meantime, we absolutely know that we need to scale the protocol. And so we kind of are threading a needle here. We're saying, okay, let's enable the architecture to swap it for post-quantum cryptography while also making inroads in scalability at the same time. And knowing that when we do swap it for the post-quantum crypto, we're just dealing with hopefully constant factor losses and improvements or transaction TPS or whatever it is. Hopefully that's the trade-off.

Right, because wouldn't a quantum attacker, let's say, for example, tomorrow a nation state gets a quantum computer, wouldn't they be incentivized to first keep it private for a little while, maybe a few months, hack into absolutely everything, and then only reveal it? I guess that's my current problem with quantum recoverability, is that it sort of gives you false sense of safety. Whereas, in fact, the attacker will probably first be discreet.

It's definitely a game theoretic kind of thing, where you could have a debate with somebody about what an actor would really do. I'm not sure. A nation state is probably going to keep it to themselves.

Yes.

And they're not going to risk somebody else finding out that they have it.

Right.

They're going to use it against their adversaries.

Right.

They're probably not going to attack crypto. However, crypto is the biggest bounty on this kind of cryptography, second to anyone else's. So there's that question. However, it depends on how the nation state gets the quantum computer.

Right.

I mean, if it's a basic leap from existing technology, then they know other people are not far behind them, so they may act completely differently.

I would assume that what will happen is that nation states will probably know that the problems that are currently in front of them, in order to actually construct their quantum computers that can actually do this, there's so many of the different problems, it's very likely that private labs are going to do it before them. Right, in my opinion. Other people are gonna debate that. Some people are way more optimistic, and they put too much hope in the competency of nation states than I do. I think it's much more likely that private labs will do it.

And also it's a gradual thing, a little bit, at least in some... There's some interstitial period where it becomes obvious that we're pretty close, and then it spirals out of control, probably likely what's going to happen. And that is enough of a lead time that people will probably find out what's going on. Some researchers will figure it out and, yeah, we'll leak it.

Yeah, yeah. So, but that's totally a hypothetical. I don't know. It could be the case that nation state will get a quantum computer, keep it to themselves, and it's the worst possible timeline. It's totally possible. I don't know. It doesn't seem realistic to me personally.

And then I guess one last question. Is it fair to say that Zcash right now is the safest chain to hold your funds, in the context of quantum computers, AI, all these things?

I think so. I think Zcash is, there's nowhere else I would want to park my money. It's the most private place to put your money, by far, in any cryptocurrency. The developers have signaled, and through their actions, and not just statements, but through actions, that they have the ability and the willingness to make changes in order to protect that money, to defend it against attacks, new attacks, to react to AI threats and everything else.

We've been developing for years different defenses against quantum computers, baking that into the protocol long before it was popular or everyone was panicking over the quantum stuff. We were already kind of thinking about this, for example, quantum recoverability, that started two years ago. This is a long time before quantum computers, people were panicking about it and stuff. We were already building that kind of infrastructure for the problem more than two years ago.

So I think we've demonstrated that we're more agile, we've demonstrated that we're more forward thinking, and that we're also very capable of responding quickly to issues, for example with Ironwind. So I would say yes. And then that's without even mentioning quantum recoverability, the fact that we are competent cryptographers.

So it's not like we're talking about people who are just throwing LLMs at the problem. Of course, they'll be agile too, and so on. We actually have good cryptographers, world-class cryptographers, working on our project. So, yeah, it just, everything's going well for using Zcash as a store of value, I think, in this crazy future that we're dealing with.

Yeah, that's cool. Thank you so much.

It's great, thanks.
