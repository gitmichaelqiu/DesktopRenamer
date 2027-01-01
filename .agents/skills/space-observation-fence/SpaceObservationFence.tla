---------------- MODULE SpaceObservationFence ----------------
EXTENDS Naturals

CONSTANTS Displays, Spaces, Generations, NoLive

LiveSpaces == Spaces \cup {NoLive}

VARIABLES latestGeneration, confirmedSpace, confirmationGeneration

vars == <<latestGeneration, confirmedSpace, confirmationGeneration>>

Init ==
    /\ latestGeneration = [display \in Displays |-> 0]
    /\ confirmedSpace = [display \in Displays |-> NoLive]
    /\ confirmationGeneration = [display \in Displays |-> 0]

BeginSwitch(display, generation) ==
    /\ generation >= latestGeneration[display]
    /\ latestGeneration' = [latestGeneration EXCEPT ![display] = generation]
    /\ confirmedSpace' = [confirmedSpace EXCEPT ![display] = NoLive]
    /\ UNCHANGED confirmationGeneration

Confirm(display, spaceID, generation) ==
    /\ generation >= latestGeneration[display]
    /\ latestGeneration' = [latestGeneration EXCEPT ![display] = generation]
    /\ confirmedSpace' = [confirmedSpace EXCEPT ![display] = spaceID]
    /\ confirmationGeneration' =
        [confirmationGeneration EXCEPT ![display] = generation]

Invalidate(display) ==
    /\ confirmedSpace' = [confirmedSpace EXCEPT ![display] = NoLive]
    /\ UNCHANGED <<latestGeneration, confirmationGeneration>>

ClearForExternalObservation(display, spaceID, liveSpaceID) ==
    /\ confirmedSpace[display] # NoLive
    /\ spaceID # confirmedSpace[display]
    /\ liveSpaceID \in Spaces
    /\ liveSpaceID # confirmedSpace[display]
    /\ confirmedSpace' = [confirmedSpace EXCEPT ![display] = NoLive]
    /\ UNCHANGED <<latestGeneration, confirmationGeneration>>

Next ==
    \/ \E display \in Displays, generation \in Generations:
        BeginSwitch(display, generation)
    \/ \E display \in Displays, spaceID \in Spaces, generation \in Generations:
        Confirm(display, spaceID, generation)
    \/ \E display \in Displays: Invalidate(display)
    \/ \E display \in Displays, spaceID \in Spaces, liveSpaceID \in Spaces:
        ClearForExternalObservation(display, spaceID, liveSpaceID)

Spec == Init /\ [][Next]_vars

ShouldIgnore(display, observedSpaceID, liveSpaceID) ==
    LET currentSpace == confirmedSpace[display]
    IN IF currentSpace = NoLive
       THEN FALSE
       ELSE observedSpaceID # currentSpace
            /\ (liveSpaceID = NoLive \/ liveSpaceID = currentSpace)

TypeOK ==
    /\ latestGeneration \in [Displays -> Generations]
    /\ confirmedSpace \in [Displays -> LiveSpaces]
    /\ confirmationGeneration \in [Displays -> Generations]

FenceGenerationIsLatest ==
    \A display \in Displays:
        IF confirmedSpace[display] = NoLive
        THEN TRUE
        ELSE confirmationGeneration[display] = latestGeneration[display]

DecisionSafe ==
    \A display \in Displays:
        \A observedSpaceID \in Spaces:
            \A liveSpaceID \in LiveSpaces:
                LET currentSpace == confirmedSpace[display]
                    ignored == ShouldIgnore(display, observedSpaceID, liveSpaceID)
                IN IF currentSpace = NoLive
                   THEN ~ignored
                   ELSE /\ (observedSpaceID = currentSpace => ~ignored)
                        /\ (liveSpaceID # NoLive /\ liveSpaceID # currentSpace => ~ignored)
                        /\ (liveSpaceID = NoLive /\ observedSpaceID # currentSpace => ignored)
=============================================================
