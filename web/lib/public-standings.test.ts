import { describe, expect, it, vi } from "vitest";
import {
  fetchPublicEvents,
  fetchPublicStandings,
  getNotPrizeEligibleRows,
  getPrizePlacementRows,
  mapPublicEventRow,
  mapPublicStandingsSnapshotPayload,
  mapBonusResultRow,
  mapLeaderboardRow,
  type PublicLeaderboardRow,
} from "./public-standings";

describe("public standings data mapping", () => {
  it("maps public leaderboard RPC rows to UI rows", () => {
    const row = mapLeaderboardRow({
      event_guest_id: "guest-1",
      public_display_name: "Brian L.",
      tournament_status: "withdrawn",
      prize_eligible: false,
      total_points: 42500,
      hands_played: 8,
      wins: 3,
      self_draw_wins: 1,
      discard_wins: 2,
      discard_losses: 4,
      rank: 1,
    });

    expect(row).toEqual({
      eventGuestId: "guest-1",
      publicDisplayName: "Brian L.",
      tournamentStatus: "withdrawn",
      prizeEligible: false,
      totalPoints: 42500,
      handsPlayed: 8,
      wins: 3,
      selfDrawWins: 1,
      discardWins: 2,
      discardLosses: 4,
      rank: 1,
    });
  });

  it("keeps withdrawn public leaderboard rows out of prize placements", () => {
    const rows = [
      mapLeaderboardRow({
        event_guest_id: "guest-1",
        public_display_name: "Alice C.",
        tournament_status: "qualified",
        prize_eligible: true,
        total_points: 40,
        hands_played: 8,
        wins: 2,
        self_draw_wins: 1,
        discard_wins: 1,
        discard_losses: 0,
        rank: 1,
      }),
      mapLeaderboardRow({
        event_guest_id: "guest-2",
        public_display_name: "Brian L.",
        tournament_status: "withdrawn",
        prize_eligible: false,
        total_points: 64,
        hands_played: 8,
        wins: 3,
        self_draw_wins: 1,
        discard_wins: 2,
        discard_losses: 1,
        rank: 2,
      }),
    ];

    expect(getPrizePlacementRows(rows).map(({ row }) => row.publicDisplayName)).toEqual([
      "Alice C.",
    ]);
    expect(getNotPrizeEligibleRows(rows).map((row) => row.publicDisplayName)).toEqual([
      "Brian L.",
    ]);
  });

  it("uses participation eligibility without a minimum hand count", () => {
    const rows: PublicLeaderboardRow[] = [
      {
        eventGuestId: "guest-1",
        publicDisplayName: "Zero Hand Participant",
        tournamentStatus: "qualified",
        prizeEligible: true,
        totalPoints: 0,
        handsPlayed: 0,
        wins: 0,
        selfDrawWins: 0,
        discardWins: 0,
        discardLosses: 0,
        rank: 1,
      },
      {
        eventGuestId: "guest-2",
        publicDisplayName: "Observer",
        tournamentStatus: "qualified",
        prizeEligible: false,
        totalPoints: 0,
        handsPlayed: 0,
        wins: 0,
        selfDrawWins: 0,
        discardWins: 0,
        discardLosses: 0,
        rank: 1,
      },
    ];

    expect(getPrizePlacementRows(rows).map(({ row }) => row.publicDisplayName)).toEqual([
      "Zero Hand Participant",
    ]);
    expect(getNotPrizeEligibleRows(rows).map((row) => row.publicDisplayName)).toEqual([
      "Observer",
    ]);
  });

  it("keeps full names out of the public row type", () => {
    const row: PublicLeaderboardRow = mapLeaderboardRow({
      event_guest_id: "guest-2",
      public_display_name: "Alice C.",
      full_name: "Alice Chen",
      email: "alice@example.com",
      phone: "555-0100",
      qualification_points: 9000,
      payment_status: "paid",
      total_points: 12000,
      hands_played: 2,
      wins: 1,
      self_draw_wins: 0,
      discard_wins: 1,
      discard_losses: 0,
      rank: 2,
    });

    expect(row.publicDisplayName).toBe("Alice C.");
    expect(row).not.toHaveProperty("fullName");
    expect(row).not.toHaveProperty("email");
    expect(row).not.toHaveProperty("phone");
    expect(row).not.toHaveProperty("qualificationPoints");
    expect(row).not.toHaveProperty("paymentStatus");
  });

  it("maps public event directory rows without private fields", () => {
    const row = mapPublicEventRow({
      event_id: "event-1",
      public_slug: "summer-open",
      title: "Summer Open",
      event_starts_at: "2026-07-23T02:00:00.000Z",
      event_timezone: "America/Los_Angeles",
      standings_updated_at: "2026-06-27T12:30:00.000Z",
      owner_user_id: "user-1",
      email: "host@example.com",
    });

    expect(row).toEqual({
      eventId: "event-1",
      publicSlug: "summer-open",
      title: "Summer Open",
      startsAt: "2026-07-23T02:00:00.000Z",
      timezone: "America/Los_Angeles",
      standingsUpdatedAt: "2026-06-27T12:30:00.000Z",
    });
    expect(row).not.toHaveProperty("ownerUserId");
    expect(row).not.toHaveProperty("email");
  });

  it("normalizes blank public event fields and nullable update timestamps", () => {
    const row = mapPublicEventRow({
      event_id: "event-2",
      public_slug: "  ",
      title: "  ",
      event_starts_at: null,
      event_timezone: null,
      standings_updated_at: null,
    });

    expect(row).toEqual({
      eventId: "event-2",
      publicSlug: "",
      title: "Mosaic event",
      startsAt: null,
      timezone: null,
      standingsUpdatedAt: null,
    });
  });

  it("preserves the event-time order returned by the public events RPC", async () => {
    const rpc = vi.fn().mockResolvedValue({
      data: [
        {
          event_id: "event-1",
          public_slug: "summer-open",
          title: "Summer Open",
          standings_updated_at: "2026-06-27T12:30:00.000Z",
        },
        {
          event_id: "event-2",
          public_slug: "autumn-open",
          title: "Autumn Open",
          standings_updated_at: "2026-06-27T13:30:00.000Z",
        },
        {
          event_id: "event-3",
          public_slug: "zeta-open",
          title: "Zeta Open",
          standings_updated_at: null,
        },
        {
          event_id: "event-5",
          public_slug: "alpha-open",
          title: "Alpha Open",
          standings_updated_at: null,
        },
        {
          event_id: "event-4",
          public_slug: "",
          title: "Broken Event",
          standings_updated_at: "2026-06-27T14:30:00.000Z",
        },
      ],
      error: null,
    });

    const result = await fetchPublicEvents({ rpc });

    expect(rpc).toHaveBeenCalledWith("get_public_events");
    expect(result.map((event) => event.publicSlug)).toEqual([
      "summer-open",
      "autumn-open",
      "zeta-open",
      "alpha-open",
    ]);
  });

  it("surfaces public event directory RPC errors", async () => {
    const rpc = vi.fn().mockResolvedValue({
      data: null,
      error: { message: "directory unavailable" },
    });

    await expect(fetchPublicEvents({ rpc })).rejects.toThrow("directory unavailable");
  });

  it("returns empty lists for empty RPC results", async () => {
    const rpc = vi
      .fn()
      .mockResolvedValueOnce({
        data: [{ event_id: "event-1", title: "Mosaic May Tournament" }],
        error: null,
      })
      .mockResolvedValue({ data: [], error: null });

    const result = await fetchPublicStandings({ rpc }, "event-1");

    expect(result.eventTitle).toBe("Mosaic May Tournament");
    expect(result.leaderboard).toEqual([]);
    expect(result.bonusResults).toEqual([]);
    expect(result.finalsLeaderboards).toEqual([]);
    expect(result.pointsTimeline).toEqual([]);
    expect(result.updatedAt).toBeNull();
    expect(rpc).toHaveBeenCalledWith("get_public_event_summary", {
      target_event_id: "event-1",
    });
    expect(rpc).toHaveBeenCalledWith("get_public_event_leaderboard", {
      target_event_id: "event-1",
    });
    expect(rpc).toHaveBeenCalledWith("get_public_event_bonus_results", {
      target_event_id: "event-1",
    });
    expect(rpc).toHaveBeenCalledWith("get_public_event_finals_leaderboard", {
      target_event_id: "event-1",
    });
    expect(rpc).toHaveBeenCalledWith("get_public_event_points_timeline", {
      target_event_id: "event-1",
    });
  });

  it("uses the latest recorded hand time for RPC fallback snapshots", async () => {
    const rpc = vi
      .fn()
      .mockResolvedValueOnce({
        data: [{ event_id: "event-1", title: "Mosaic May Tournament" }],
        error: null,
      })
      .mockResolvedValueOnce({ data: [], error: null })
      .mockResolvedValueOnce({ data: [], error: null })
      .mockResolvedValueOnce({ data: [], error: null })
      .mockResolvedValueOnce({
        data: [
          {
            hand_index: 1,
            hand_result_id: "hand-1",
            recorded_at: "2026-05-24T12:03:00.000Z",
            table_label: "Table 1",
            event_guest_id: "guest-1",
            public_display_name: "Alice C.",
            points_delta: 64,
            total_points: 64,
            rank: 1,
          },
          {
            hand_index: 2,
            hand_result_id: "hand-2",
            recorded_at: "2026-05-24T12:05:00.000Z",
            table_label: "Table 1",
            event_guest_id: "guest-1",
            public_display_name: "Alice C.",
            points_delta: 64,
            total_points: 128,
            rank: 1,
          },
        ],
        error: null,
      });

    const result = await fetchPublicStandings({ rpc }, "event-1");

    expect(result.updatedAt).toBe("2026-05-24T12:05:00.000Z");
  });

  it("treats missing public summaries as unavailable events", async () => {
    const rpc = vi
      .fn()
      .mockResolvedValueOnce({ data: [], error: null })
      .mockResolvedValue({ data: [], error: null });

    await expect(fetchPublicStandings({ rpc }, "event-1")).rejects.toThrow(
      "Public event not found.",
    );
  });

  it("loads public standings snapshots by event slug and exposes the resolved event id", async () => {
    const maybeSingle = vi.fn().mockResolvedValue({
      data: {
        event_id: "event-1",
        public_slug: "fv-mahjong-1",
        payload: {
          eventTitle: "FV Mahjong 1",
          leaderboard: [],
          bonusResults: [],
          finalsLeaderboards: [],
          updatedAt: "2026-05-24T12:01:00.000Z",
        },
        updated_at: "2026-05-24T12:01:01.000Z",
      },
      error: null,
    });
    const eq = vi.fn(() => ({ maybeSingle }));
    const select = vi.fn(() => ({ eq }));
    const from = vi.fn(() => ({ select }));
    const rpc = vi.fn();

    const result = await fetchPublicStandings({ from, rpc }, "fv-mahjong-1");

    expect(select).toHaveBeenCalledWith("event_id, public_slug, payload, updated_at");
    expect(eq).toHaveBeenCalledWith("public_slug", "fv-mahjong-1");
    expect(rpc).not.toHaveBeenCalled();
    expect(result.eventId).toBe("event-1");
    expect(result.eventSlug).toBe("fv-mahjong-1");
    expect(result.bonusResults).toEqual([]);
    expect(result.finalsLeaderboards).toEqual([]);
  });

  it("loads public standings from the cached snapshot before falling back to RPCs", async () => {
    const maybeSingle = vi.fn().mockResolvedValue({
      data: {
        event_id: "event-1",
        public_slug: "fv-mahjong-1",
        payload: {
          eventTitle: "FV Mahjong 1",
          leaderboard: [
            {
              eventGuestId: "guest-1",
              publicDisplayName: "Caren L.",
              prizeEligible: true,
              totalPoints: 1024,
              handsPlayed: 15,
              wins: 7,
              selfDrawWins: 2,
              discardWins: 5,
              discardLosses: 0,
              rank: 1,
            },
          ],
          bonusResults: [],
          finalsLeaderboards: [
            {
              tableRole: "table_of_champions",
              title: "Table of Champions",
              tableLabel: "Table 1",
              hasScores: true,
              rows: [
                {
                  eventGuestId: "guest-2",
                  publicDisplayName: "Brian L.",
                  seatIndex: 1,
                  totalPoints: 64,
                  handsPlayed: 2,
                  wins: 1,
                  rank: 1,
                },
              ],
            },
          ],
          updatedAt: "2026-05-24T12:01:00.000Z",
        },
        updated_at: "2026-05-24T12:01:01.000Z",
      },
      error: null,
    });
    const eq = vi.fn(() => ({ maybeSingle }));
    const select = vi.fn(() => ({ eq }));
    const from = vi.fn(() => ({ select }));
    const rpc = vi.fn();

    const result = await fetchPublicStandings({ from, rpc }, "event-1");

    expect(from).toHaveBeenCalledWith("public_event_standings_snapshots");
    expect(select).toHaveBeenCalledWith("event_id, public_slug, payload, updated_at");
    expect(eq).toHaveBeenCalledWith("event_id", "event-1");
    expect(rpc).not.toHaveBeenCalled();
    expect(result).toEqual({
      eventId: "event-1",
      eventSlug: "fv-mahjong-1",
      eventTitle: "FV Mahjong 1",
      leaderboard: [
        {
          eventGuestId: "guest-1",
          publicDisplayName: "Caren L.",
          prizeEligible: true,
          totalPoints: 1024,
          handsPlayed: 15,
          wins: 7,
          selfDrawWins: 2,
          discardWins: 5,
          discardLosses: 0,
          rank: 1,
        },
      ],
      bonusResults: [],
      finalsLeaderboards: [
        {
          tableRole: "table_of_champions",
          title: "Table of Champions",
          tableLabel: "Table 1",
          hasScores: true,
          rows: [
            {
              eventGuestId: "guest-2",
              publicDisplayName: "Brian L.",
              seatIndex: 1,
              totalPoints: 64,
              handsPlayed: 2,
              wins: 1,
              rank: 1,
            },
          ],
        },
      ],
      pointsTimeline: [],
      updatedAt: "2026-05-24T12:01:00.000Z",
    });
  });

  it("maps public standings snapshot payloads defensively", () => {
    expect(
      mapPublicStandingsSnapshotPayload(
        {
          eventTitle: "  FV Mahjong 1  ",
          leaderboard: [
            {
              eventGuestId: "guest-1",
              publicDisplayName: "  Caren L.  ",
              totalPoints: "1024",
              handsPlayed: "15",
              wins: "7",
              selfDrawWins: "2",
              discardWins: "5",
              discardLosses: "0",
              rank: "1",
            },
          ],
          bonusResults: [
            {
              eventGuestId: "guest-2",
              publicDisplayName: "  CJ  ",
              resultLabel: "  Table of Champions  ",
              placement: "1",
              pointsDelta: "384",
            },
          ],
          finalsLeaderboards: [
            {
              tableRole: "table_of_redemption",
              title: "  Table of Redemption  ",
              tableLabel: "  Table 2  ",
              rows: [
                {
                  eventGuestId: "guest-3",
                  publicDisplayName: "  Dana P.  ",
                  seatIndex: "2",
                  totalPoints: "-16",
                  handsPlayed: "3",
                  wins: "1",
                  rank: "2",
                },
              ],
            },
          ],
        },
        "2026-05-24T12:02:00.000Z",
      ),
    ).toEqual({
      eventTitle: "FV Mahjong 1",
      leaderboard: [
        {
          eventGuestId: "guest-1",
          publicDisplayName: "Caren L.",
          totalPoints: 1024,
          handsPlayed: 15,
          wins: 7,
          selfDrawWins: 2,
          discardWins: 5,
          discardLosses: 0,
          rank: 1,
        },
      ],
      bonusResults: [
        {
          eventGuestId: "guest-2",
          publicDisplayName: "CJ",
          resultLabel: "Table of Champions",
          placement: 1,
          pointsDelta: 384,
        },
      ],
      finalsLeaderboards: [
        {
          tableRole: "table_of_redemption",
          title: "Table of Redemption",
          tableLabel: "Table 2",
          hasScores: true,
          rows: [
            {
              eventGuestId: "guest-3",
              publicDisplayName: "Dana P.",
              seatIndex: 2,
              totalPoints: -16,
              handsPlayed: 3,
              wins: 1,
              rank: 2,
            },
          ],
        },
      ],
      pointsTimeline: [],
      updatedAt: "2026-05-24T12:02:00.000Z",
    });
  });

  it("preserves an explicit null last-hand timestamp in snapshot payloads", () => {
    const snapshot = mapPublicStandingsSnapshotPayload(
      {
        eventTitle: "FV Mahjong 1",
        leaderboard: [],
        bonusResults: [],
        updatedAt: null,
      },
      "2026-07-23T19:35:25.485381Z",
    );

    expect(snapshot.updatedAt).toBeNull();
  });

  it("maps public points timeline snapshots defensively", () => {
    expect(
      mapPublicStandingsSnapshotPayload(
        {
          eventTitle: "FV Mahjong 1",
          leaderboard: [],
          bonusResults: [],
          pointsTimeline: [
            {
              handIndex: "2",
              handResultId: "hand-2",
              recordedAt: "2026-05-24T12:03:00.000Z",
              tableLabel: "  Table 3  ",
              players: [
                {
                  eventGuestId: "guest-1",
                  publicDisplayName: "  ",
                  pointsDelta: "not a number",
                  totalPoints: "512",
                  rank: "1",
                },
              ],
            },
            null,
            {
              handIndex: "bad",
              players: null,
            },
          ],
        },
        "2026-05-24T12:02:00.000Z",
      ).pointsTimeline,
    ).toEqual([
      {
        handIndex: 2,
        handResultId: "hand-2",
        recordedAt: "2026-05-24T12:03:00.000Z",
        tableLabel: "Table 3",
        players: [
          {
            eventGuestId: "guest-1",
            publicDisplayName: "Player",
            pointsDelta: 0,
            totalPoints: 512,
            rank: 1,
          },
        ],
      },
      {
        handIndex: 0,
        handResultId: "",
        recordedAt: null,
        tableLabel: "Table",
        players: [],
      },
      {
        handIndex: 0,
        handResultId: "",
        recordedAt: null,
        tableLabel: "Table",
        players: [],
      },
    ]);
  });

  it("groups flat public points timeline snapshot rows from SQL", () => {
    expect(
      mapPublicStandingsSnapshotPayload(
        {
          eventTitle: "FV Mahjong 1",
          leaderboard: [],
          bonusResults: [],
          pointsTimeline: [
            {
              handIndex: 2,
              handResultId: "hand-2",
              recordedAt: "2026-05-24T12:04:00.000Z",
              tableLabel: "Table 1",
              eventGuestId: "guest-3",
              publicDisplayName: "Caren W.",
              pointsDelta: 18,
              totalPoints: 64,
              rank: 2,
            },
            {
              handIndex: 1,
              handResultId: "hand-1",
              recordedAt: "2026-05-24T12:03:00.000Z",
              tableLabel: "  ",
              eventGuestId: "guest-2",
              publicDisplayName: null,
              pointsDelta: "bad",
              totalPoints: 64,
              rank: null,
            },
            {
              handIndex: 2,
              handResultId: "hand-2",
              recordedAt: "2026-05-24T12:04:00.000Z",
              tableLabel: "Table 1",
              eventGuestId: "guest-1",
              publicDisplayName: "Alice C.",
              pointsDelta: -18,
              totalPoints: 128,
              rank: 1,
            },
          ],
        },
        null,
      ).pointsTimeline,
    ).toEqual([
      {
        handIndex: 1,
        handResultId: "hand-1",
        recordedAt: "2026-05-24T12:03:00.000Z",
        tableLabel: "Table",
        players: [
          {
            eventGuestId: "guest-2",
            publicDisplayName: "Player",
            pointsDelta: 0,
            totalPoints: 64,
            rank: 0,
          },
        ],
      },
      {
        handIndex: 2,
        handResultId: "hand-2",
        recordedAt: "2026-05-24T12:04:00.000Z",
        tableLabel: "Table 1",
        players: [
          {
            eventGuestId: "guest-1",
            publicDisplayName: "Alice C.",
            pointsDelta: -18,
            totalPoints: 128,
            rank: 1,
          },
          {
            eventGuestId: "guest-3",
            publicDisplayName: "Caren W.",
            pointsDelta: 18,
            totalPoints: 64,
            rank: 2,
          },
        ],
      },
    ]);
  });

  it("defaults missing public points timeline snapshots to an empty list", () => {
    expect(
      mapPublicStandingsSnapshotPayload(
        {
          eventTitle: "FV Mahjong 1",
          leaderboard: [],
          bonusResults: [],
          pointsTimeline: null,
        },
        null,
      ).pointsTimeline,
    ).toEqual([]);
  });

  it("groups public finals leaderboard RPC rows into finals tables", async () => {
    const rpc = vi
      .fn()
      .mockResolvedValueOnce({
        data: [{ event_id: "event-1", title: "Mosaic May Tournament" }],
        error: null,
      })
      .mockResolvedValueOnce({ data: [], error: null })
      .mockResolvedValueOnce({ data: [], error: null })
      .mockResolvedValueOnce({
        data: [
          {
            bonus_table_role: "table_of_champions",
            table_label: "Table 1",
            event_guest_id: "guest-1",
            public_display_name: "Alice C.",
            seat_index: 0,
            total_points: 128,
            hands_played: 3,
            wins: 2,
            rank: 1,
          },
          {
            bonus_table_role: "table_of_champions",
            table_label: "Table 1",
            event_guest_id: "guest-2",
            public_display_name: "Brian L.",
            seat_index: 1,
            total_points: 64,
            hands_played: 3,
            wins: 1,
            rank: 2,
          },
          {
            bonus_table_role: "table_of_redemption",
            table_label: "Table 2",
            event_guest_id: "guest-3",
            public_display_name: "Caren W.",
            seat_index: 0,
            total_points: 0,
            hands_played: 0,
            wins: 0,
            rank: 1,
          },
        ],
        error: null,
      })
      .mockResolvedValue({ data: [], error: null });

    const result = await fetchPublicStandings({ rpc }, "event-1");

    expect(result.finalsLeaderboards).toEqual([
      {
        tableRole: "table_of_champions",
        title: "Table of Champions",
        tableLabel: "Table 1",
        hasScores: true,
        rows: [
          {
            eventGuestId: "guest-1",
            publicDisplayName: "Alice C.",
            seatIndex: 0,
            totalPoints: 128,
            handsPlayed: 3,
            wins: 2,
            rank: 1,
          },
          {
            eventGuestId: "guest-2",
            publicDisplayName: "Brian L.",
            seatIndex: 1,
            totalPoints: 64,
            handsPlayed: 3,
            wins: 1,
            rank: 2,
          },
        ],
      },
      {
        tableRole: "table_of_redemption",
        title: "Table of Redemption",
        tableLabel: "Table 2",
        hasScores: false,
        rows: [
          {
            eventGuestId: "guest-3",
            publicDisplayName: "Caren W.",
            seatIndex: 0,
            totalPoints: 0,
            handsPlayed: 0,
            wins: 0,
            rank: 1,
          },
        ],
      },
    ]);
  });

  it("groups public points timeline RPC rows into sorted hands", async () => {
    const rpc = vi
      .fn()
      .mockResolvedValueOnce({
        data: [{ event_id: "event-1", title: "Mosaic May Tournament" }],
        error: null,
      })
      .mockResolvedValueOnce({ data: [], error: null })
      .mockResolvedValueOnce({ data: [], error: null })
      .mockResolvedValueOnce({ data: [], error: null })
      .mockResolvedValueOnce({
        data: [
          {
            hand_index: 2,
            hand_result_id: "hand-2",
            recorded_at: "2026-05-24T12:04:00.000Z",
            table_label: "Table 1",
            event_guest_id: "guest-3",
            public_display_name: "Caren W.",
            points_delta: 18,
            total_points: 64,
            rank: 2,
          },
          {
            hand_index: 1,
            hand_result_id: "hand-1",
            recorded_at: "2026-05-24T12:03:00.000Z",
            table_label: "Table 1",
            event_guest_id: "guest-2",
            public_display_name: null,
            points_delta: "bad",
            total_points: 64,
            rank: null,
          },
          {
            hand_index: 2,
            hand_result_id: "hand-2",
            recorded_at: "2026-05-24T12:04:00.000Z",
            table_label: "Table 1",
            event_guest_id: "guest-1",
            public_display_name: "Alice C.",
            points_delta: -18,
            total_points: 128,
            rank: 1,
          },
        ],
        error: null,
      });

    const result = await fetchPublicStandings({ rpc }, "event-1");

    expect(rpc).toHaveBeenCalledWith("get_public_event_points_timeline", {
      target_event_id: "event-1",
    });
    expect(result.pointsTimeline).toEqual([
      {
        handIndex: 1,
        handResultId: "hand-1",
        recordedAt: "2026-05-24T12:03:00.000Z",
        tableLabel: "Table 1",
        players: [
          {
            eventGuestId: "guest-2",
            publicDisplayName: "Player",
            pointsDelta: 0,
            totalPoints: 64,
            rank: 0,
          },
        ],
      },
      {
        handIndex: 2,
        handResultId: "hand-2",
        recordedAt: "2026-05-24T12:04:00.000Z",
        tableLabel: "Table 1",
        players: [
          {
            eventGuestId: "guest-1",
            publicDisplayName: "Alice C.",
            pointsDelta: -18,
            totalPoints: 128,
            rank: 1,
          },
          {
            eventGuestId: "guest-3",
            publicDisplayName: "Caren W.",
            pointsDelta: 18,
            totalPoints: 64,
            rank: 2,
          },
        ],
      },
    ]);
  });

  it("maps public bonus result RPC rows", () => {
    expect(
      mapBonusResultRow({
        event_guest_id: "guest-3",
        public_display_name: "Cher",
        result_label: "Table of Champions",
        placement: 1,
        points_delta: 5000,
      }),
    ).toEqual({
      eventGuestId: "guest-3",
      publicDisplayName: "Cher",
      resultLabel: "Table of Champions",
      placement: 1,
      pointsDelta: 5000,
    });
  });
});
