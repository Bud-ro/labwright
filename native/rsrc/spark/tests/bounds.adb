with Ada.Text_IO;   use Ada.Text_IO;
with Lw;           use Lw;
with Lw.Geometry;  use Lw.Geometry;
with Lw.Route;     use Lw.Route;
with Lw.Wire_Fit;  use Lw.Wire_Fit;
with Lw.Draw_Hidden;
with Lw.Wire_Work;  use Lw.Wire_Work;

procedure Bounds is

   Failures : Natural := 0;
   Checks   : Natural := 0;

   procedure Expect (Ok : Boolean; What : String) is
   begin
      Checks := Checks + 1;
      if not Ok then
         Failures := Failures + 1;
         Put_Line ("FAIL " & What);
      end if;
   end Expect;

   Route_Right : constant U8 := 16#08#;
   Down_Right  : constant U8 := 16#05#;
   Pop         : constant U8 := 16#03#;
   Pairs       : constant := (Max_Point_Count - 2) / 2;
   Far_Apart   : constant := 2 ** 16;

   R      : Branch := (Points => 0, Modes => [others => 0], N_Modes => 0, Lengths => [others => 0], N_Lengths => 0);
   T      : Tree := Blank_Tree;
   E      : Ends := Blank_Ends;
   Result : Fidelity;
   Last   : Point;
   Origin : Point;
   M      : Multiset := Empty_Set (Max_Tried);
   Added  : Boolean;
   Kept   : Boolean := True;

begin
   R.Modes (0) := Route_Right;
   for K in Big range 0 .. Pairs - 1 loop
      R.Modes (1 + 2 * K) := Down_Right;
      R.Modes (2 + 2 * K) := Pop;
   end loop;
   R.N_Modes := 1 + 2 * Pairs;
   R.N_Lengths := R.N_Modes;
   R.Points := R.N_Modes + 1;
   for K in 0 .. R.N_Modes - 1 loop
      R.Lengths (K) := Run_Length (K + 1);
   end loop;
   Walk_Branch (R, (0, 0), T);
   Expect (T.Runs = 1 + Pairs, "a branch of a byte's points walks into one run per pop and one more");
   Expect (T.Runs * End_Candidates > 256, "its candidate origins outnumber 256");
   E.N := T.Runs + 1;
   E.Strip (1) := Known_Point ((0, 0));
   E.Point (1) := Known_Point ((Far_Apart, 0));
   E.Alt (1) := Known_Point ((2 * Far_Apart, 0));
   Last := Leaf (T, T.Runs - 1);
   Origin := (X => 2 * Far_Apart - Last.X, Y => -Last.Y);
   E.Anchor (0) := Known_Rect ((Left => Origin.X, Top => Origin.Y, Right => Origin.X + 1, Bottom => Origin.Y + 1));
   Reverse_Solved (R, E, T, Result);
   Expect (Result = Walked, "the tail's last candidate origin is tried and solves the route");
   Expect (T.Points (0) = Origin, "the solved route starts at that origin");
   for K in 0 .. Max_Tried - 1 loop
      Add_Point (M, (X => I32 (K), Y => 0), 1, Added);
      Kept := Kept and then Added;
   end loop;
   Expect (Kept, "every tried origin within the bound is kept");
   Add_Point (M, (X => -1, Y => 0), 1, Added);
   Expect (not Added, "a tried origin past the bound is refused");
   Add_Point (M, (X => 0, Y => 0), 1, Added);
   Expect (Added, "an origin already tried is counted at the bound");
   Expect (not Lw.Draw_Hidden.Overlaps ((1, 0, 0, 10, 10), (1, 8, 0, 18, 10)), "a fifth exactly does not overlap");
   Expect (Lw.Draw_Hidden.Overlaps ((1, 0, 0, 10, 10), (1, 7, 3, 17, 10)), "more than a fifth overlaps");
   Expect (Lw.Draw_Hidden.Overlaps ((1, -2 ** 30, -2 ** 30, 2 ** 30, 2 ** 30), (1, -2 ** 30, -2 ** 30, 2 ** 30, 2 ** 30)),
           "the widest boxes overlap without overflow");
   Expect (not Lw.Draw_Hidden.Overlaps ((1, -2 ** 30, -2 ** 30, 0, 2 ** 30), (1, -1, -2 ** 30, 2 ** 30, 2 ** 30)),
           "a sliver of the widest boxes does not overlap");
   Put_Line ("bounds checks" & Checks'Image & "  failures" & Failures'Image);
   if Failures /= 0 then
      raise Program_Error;
   end if;
end Bounds;
