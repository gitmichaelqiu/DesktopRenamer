---------------- MODULE SpaceObservationFenceMutation ----------------
EXTENDS SpaceObservationFence

BrokenShouldIgnore(display, observedSpaceID, liveSpaceID) ==
    LET currentSpace == confirmedSpace[display]
    IN IF currentSpace = NoLive
       THEN FALSE
       ELSE observedSpaceID # currentSpace

BrokenDecisionSafe ==
    \A display \in Displays:
        \A observedSpaceID \in Spaces:
            \A liveSpaceID \in LiveSpaces:
                LET currentSpace == confirmedSpace[display]
                    ignored == BrokenShouldIgnore(display, observedSpaceID, liveSpaceID)
                IN IF currentSpace = NoLive
                   THEN ~ignored
                   ELSE /\ (observedSpaceID = currentSpace => ~ignored)
                        /\ (liveSpaceID # NoLive /\ liveSpaceID # currentSpace => ~ignored)
                        /\ (liveSpaceID = NoLive /\ observedSpaceID # currentSpace => ignored)

BrokenSpec == Init /\ [][Next]_vars
=============================================================
