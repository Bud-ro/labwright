with Lw.Attach; use Lw.Attach;

package body Lw.Wire_Fit is

   Min_Branch_Ends : constant := 3;

   procedure Add_Point (M : in out Multiset; P : Point; Times : Natural; Added : out Boolean) is
   begin
      Added := True;
      for K in 0 .. M.N - 1 loop
         if M.Points (K) = P then
            M.Counts (K) := (if M.Counts (K) <= Natural'Last - Times then M.Counts (K) + Times else Natural'Last);
            return;
         end if;
      end loop;
      if M.N = M.Room then
         Added := False;
         return;
      end if;
      M.Points (M.N) := P;
      M.Counts (M.N) := Times;
      M.N := M.N + 1;
   end Add_Point;

   function Has (M : Multiset; P : Point) return Boolean is
     (for some K in 0 .. M.N - 1 => M.Counts (K) > 0 and then M.Points (K) = P);

   procedure Take (M : in out Multiset; P : Point) is
   begin
      for K in 0 .. M.N - 1 loop
         if M.Points (K) = P and then M.Counts (K) > 0 then
            M.Counts (K) := M.Counts (K) - 1;
            return;
         end if;
      end loop;
   end Take;

   function Shifted (P : Point; Origin : Point) return Point is ((X => Add (P.X, Origin.X), Y => Add (P.Y, Origin.Y)));

   procedure Leaves (T : Tree; M : out Multiset; Ok : out Boolean) with
     Post => M.Room = Max_Branch_Runs
   is
   begin
      M := Empty_Set (Max_Branch_Runs);
      Ok := True;
      for K in 0 .. T.Runs - 1 loop
         pragma Loop_Invariant (M.Room = Max_Branch_Runs);
         Add_Point (M, Leaf (T, K), 1, Ok);
         exit when not Ok;
      end loop;
   end Leaves;

   procedure Fill
     (Pool : Byte_Array; Objects : Object_Row_Array; Facts : Facts_Array; Attach_Of : U32_Array; Predates : Boolean;
      E    : in out Ends)
   is
      Row      : Maybe_Row;
      Constant_Box : Maybe_Rect;
      Element  : Maybe_Rect;
   begin
      for I in 0 .. E.N - 1 loop
         Row := Safe (Objects, E.Rows (I));
         Constant_Box := Constant_Bounds (Pool, Objects, Predates, Row);
         E.Rect (I) := Terminal_Bounds (Objects, Facts, Attach_Of, Predates, Row);
         if not E.Rect (I).Known then
            E.Rect (I) := Constant_Box;
         end if;
         E.Point (I) := Point_From (Objects, Attach_Of, Predates, E.Rect (I), Row);
         if not E.Point (I).Known then
            E.Point (I) := Primitive_Attach (Objects, Facts, Row);
         end if;
         Element := Constant_Element_Bounds (Objects, Predates, Row);
         E.Alt (I) :=
           (if Element.Known and then E.Point (I).Known then Point_From (Objects, Attach_Of, Predates, Element, Row)
            else No_Point);
         E.Strip (I) := Strip_Target (Objects, Attach_Of, Row, E.Rect (I), E.Point (I));
         E.Anchor (I) := (if Constant_Box.Known then Constant_Box else Owner_Bounds (Objects, Row));
      end loop;
   end Fill;

   type Candidates is array (0 .. 3) of Maybe_Point;

   procedure Try_Closed
     (R : Two; A : Maybe_Point; B : Maybe_Point; Out_B : in out Bends; Hit : in out Boolean) with
     Post => (if Hit then Out_B.N >= 1)
   is
      Ok : Boolean;
   begin
      if Hit then
         if Out_B.N = 0 then
            Hit := False;
         end if;
         return;
      end if;
      Closed (R, A, B, Out_B, Ok);
      Hit := Ok;
   end Try_Closed;

   procedure Dco_Child_Tier
     (Objects : Object_Row_Array; Facts : Facts_Array; Predates : Boolean; R : Two; E : Ends;
      Out_B   : in out Bends; Result : out Fidelity)
   with
     Pre  => Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length,
     Post => (if Result /= No_Fidelity then Out_B.N >= 1)
   is
      F0      : constant Dco_Child := Dco_Child_Of (Objects, Facts, Predates, Safe (Objects, E.Rows (0)));
      F1      : constant Dco_Child := Dco_Child_Of (Objects, Facts, Predates, Safe (Objects, E.Rows (1)));
      Use0    : constant Boolean := not E.Point (0).Known and then F0.Known;
      Use1    : constant Boolean := not E.Point (1).Known and then F1.Known;
      Sources : Candidates := [others => No_Point];
      Targets : Candidates := [others => No_Point];
      Hit     : Boolean := False;
      Ok      : Boolean;
      Far     : Maybe_Rect;
   begin
      Result := No_Fidelity;
      if not Use0 and then not Use1 then
         return;
      end if;
      if Use0 then
         Sources (0) := Known_Point (F0.Centre);
      else
         Sources (0) := E.Point (0);
         Sources (1) := E.Alt (0);
      end if;
      if Use1 then
         Targets (0) := Known_Point (F1.Centre);
      else
         Targets (0) := E.Strip (1);
         Targets (1) := E.Point (1);
         Targets (2) := E.Alt (1);
      end if;
      for S of Sources loop
         if S.Known then
            for T of Targets loop
               if T.Known then
                  Try_Closed (R, S, T, Out_B, Hit);
               end if;
            end loop;
         end if;
      end loop;
      if Hit then
         Result := Closed_Route;
         return;
      end if;
      if Use0 and then F0.Wide_Row and then not E.Point (1).Known then
         Far := E.Anchor (1);
         if Far.Known then
            Walk_Anchored (R, F0.Centre, 0, Far.Box, Out_B, Ok);
            if Ok then
               Result := Walked;
            end if;
         end if;
      elsif Use1 and then F1.Wide_Row and then not E.Point (0).Known then
         Far := E.Anchor (0);
         if Far.Known then
            Walk_Anchored (R, F1.Centre, 1, Far.Box, Out_B, Ok);
            if Ok then
               Result := Walked;
            end if;
         end if;
      end if;
   end Dco_Child_Tier;

   procedure Two_Points
     (Pool : Byte_Array; Objects : Object_Row_Array; Facts : Facts_Array; Attach_Of : U32_Array; Predates : Boolean;
      R    : Two; E : Ends; Out_B : in out Bends; Result : out Fidelity)
   is
      Hit      : Boolean := False;
      Ok       : Boolean;
      Anchored : Natural range 0 .. 1;
      Point_At : Point;
      Far      : Maybe_Rect;
   begin
      Try_Closed (R, E.Point (0), E.Strip (1), Out_B, Hit);
      Try_Closed (R, E.Alt (0), E.Strip (1), Out_B, Hit);
      Try_Closed (R, E.Point (0), E.Point (1), Out_B, Hit);
      Try_Closed (R, E.Alt (0), E.Point (1), Out_B, Hit);
      Try_Closed (R, E.Point (0), E.Alt (1), Out_B, Hit);
      Try_Closed (R, E.Alt (0), E.Alt (1), Out_B, Hit);
      if Hit then
         Result := Closed_Route;
         return;
      end if;
      if E.Point (0).Known and then not E.Point (1).Known then
         Anchored := 0;
         Point_At := E.Point (0).P;
      elsif E.Point (1).Known and then not E.Point (0).Known then
         Anchored := 1;
         Point_At := E.Point (1).P;
      else
         Dco_Child_Tier (Objects, Facts, Predates, R, E, Out_B, Result);
         return;
      end if;
      Far := E.Anchor (End_Slot (1 - Anchored));
      if Exact_Attach (Pool, Objects, Attach_Of, Predates, Safe (Objects, E.Rows (End_Slot (Anchored))))
        and then Far.Known
      then
         Walk_Anchored (R, Point_At, Anchored, Far.Box, Out_B, Ok);
         if Ok then
            Result := Walked;
            return;
         end if;
      end if;
      Dco_Child_Tier (Objects, Facts, Predates, R, E, Out_B, Result);
   end Two_Points;

   procedure Closes_On_Measured_Axis
     (Objects : Object_Row_Array; Facts : Facts_Array; R : Two; E : Ends; Out_B : in out Bends; Ok : out Boolean)
   is
      Box         : constant Maybe_Rect := E.Anchor (1);
      T           : constant Partial := Primitive_Terminal (Objects, Facts, Safe (Objects, E.Rows (1)));
      Walked_Ok   : Boolean;
      Face_X      : I32;
      Face_Y      : I32;
      Destination : Point;
   begin
      Ok := False;
      if not E.Point (0).Known or else E.Point (1).Known or else not Box.Known or else not T.Known then
         return;
      end if;
      Walk_Bends (R, E.Point (0).P, Out_B, Walked_Ok);
      if not Walked_Ok then
         return;
      end if;
      Face_X := (if Out_B.Closing_Sign > 0 then Box.Box.Left else Sub (Box.Box.Right, 1));
      Face_Y := (if Out_B.Closing_Sign > 0 then Box.Box.Top else Sub (Box.Box.Bottom, 1));
      if Out_B.Closing_Horizontal then
         if not T.Has_Y then
            return;
         end if;
         Destination := (X => Face_X, Y => T.Y);
      else
         if not T.Has_X then
            return;
         end if;
         Destination := (X => T.X, Y => Face_Y);
      end if;
      Closed (R, E.Point (0), Known_Point (Destination), Out_B, Ok);
   end Closes_On_Measured_Axis;

   function Ends_Runs (T : Tree; E : Ends) return Boolean is (T.Runs = E.N - 1);

   procedure Match
     (M : in out Multiset; C : Candidates; Found : out Boolean)
   is
   begin
      Found := False;
      for P of C loop
         if P.Known and then Has (M, P.P) then
            Take (M, P.P);
            Found := True;
            return;
         end if;
      end loop;
   end Match;

   function Child_Centre
     (Objects : Object_Row_Array; Facts : Facts_Array; Predates : Boolean; Row : Maybe_Row) return Maybe_Point
   is (if Dco_Child_Of (Objects, Facts, Predates, Row).Known then Known_Point (Dco_Child_Of (Objects, Facts, Predates, Row).Centre)
       else No_Point)
   with Pre => Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length
     and then Row < Objects'Length;

   procedure Shippable_From
     (R : Branch; E : Ends; Origin : Point; T : in out Tree; Result : out Fidelity)
   is
      M      : Multiset;
      Fully  : Boolean := True;
      Found  : Boolean;
      Ok     : Boolean;
   begin
      Result := No_Fidelity;
      Walk_Branch (R, Origin, T);
      if not Ends_Runs (T, E) then
         return;
      end if;
      Leaves (T, M, Ok);
      if not Ok then
         return;
      end if;
      for I in 1 .. E.N - 1 loop
         if not E.Point (I).Known then
            Fully := False;
         else
            Match (M, [E.Strip (I), E.Point (I), E.Alt (I), No_Point], Found);
            if not Found then
               return;
            end if;
         end if;
      end loop;
      Result := (if Fully then Closed_Route else Walked);
   end Shippable_From;

   function Closes_All (E : Ends; Local : Multiset; Origin : Point) return Boolean is
      M     : Multiset := Empty_Set (Max_Branch_Runs);
      Found : Boolean;
      Added : Boolean;
   begin
      for K in 0 .. Local.N - 1 loop
         pragma Loop_Invariant (M.Room = Max_Branch_Runs);
         Add_Point (M, Shifted (Local.Points (K), Origin), Local.Counts (K), Added);
         if not Added then
            return False;
         end if;
      end loop;
      for I in 1 .. E.N - 1 loop
         if E.Point (I).Known then
            Match (M, [E.Strip (I), E.Point (I), E.Alt (I), No_Point], Found);
            if not Found then
               return False;
            end if;
         end if;
      end loop;
      return True;
   end Closes_All;

   function Holds (B : Rect; P : Point) return Boolean is
     (P.X >= B.Left and then P.X < B.Right and then P.Y >= B.Top and then P.Y < B.Bottom);

   procedure Reverse_Solved (R : Branch; E : Ends; T : in out Tree; Result : out Fidelity) is
      Head   : constant Maybe_Rect := E.Anchor (0);
      Local  : Multiset;
      Tried  : Multiset := Empty_Set (Max_Tried);
      Ok     : Boolean;
      Seed   : End_Count := 0;
      Solved : Maybe_Point := No_Point;
      Lf     : Point;
      Origin : Point;
      Cands  : Candidates;
   begin
      Result := No_Fidelity;
      if not Head.Known then
         return;
      end if;
      Walk_Branch (R, (0, 0), T);
      if not Ends_Runs (T, E) then
         return;
      end if;
      Leaves (T, Local, Ok);
      if not Ok then
         return;
      end if;
      for I in 1 .. E.N - 1 loop
         if E.Point (I).Known then
            Seed := I;
            exit;
         end if;
      end loop;
      if Seed = 0 then
         return;
      end if;
      Cands := [E.Strip (Seed), E.Point (Seed), E.Alt (Seed), No_Point];
      for K in 0 .. T.Runs - 1 loop
         begin
            Lf := Leaf (T, K);
            for C of Cands loop
               if C.Known then
                  Origin := (X => Sub (C.P.X, Lf.X), Y => Sub (C.P.Y, Lf.Y));
                  if not Has (Tried, Origin) then
                     Add_Point (Tried, Origin, 1, Ok);
                     if not Ok then
                        return;
                     end if;
                     if Holds (Head.Box, Origin) and then Closes_All (E, Local, Origin) then
                        if Solved.Known then
                           return;
                        end if;
                        Solved := Known_Point (Origin);
                     end if;
                  end if;
               end if;
            end loop;
         end;
      end loop;
      if not Solved.Known then
         return;
      end if;
      Walk_Branch (R, Solved.P, T);
      Result := Walked;
   end Reverse_Solved;

   procedure Shippable (R : Branch; E : Ends; T : in out Tree; Result : out Fidelity) is
   begin
      Result := No_Fidelity;
      if E.N < Min_Branch_Ends then
         return;
      end if;
      if not E.Point (0).Known then
         Reverse_Solved (R, E, T, Result);
         return;
      end if;
      Shippable_From (R, E, E.Point (0).P, T, Result);
      if Result = No_Fidelity and then E.Alt (0).Known then
         Shippable_From (R, E, E.Alt (0).P, T, Result);
      end if;
   end Shippable;

   procedure Dco_Child_Tree
     (Objects : Object_Row_Array; Facts : Facts_Array; Predates : Boolean; R : Branch; E : Ends; T : in out Tree;
      Result  : out Fidelity)
   with
     Pre => Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length
   is
      Origin : constant Maybe_Point := Child_Centre (Objects, Facts, Predates, Safe (Objects, E.Rows (0)));
      M      : Multiset;
      Found  : Boolean;
      Ok     : Boolean;
   begin
      Result := No_Fidelity;
      if E.N < Min_Branch_Ends or else E.Point (0).Known or else not Origin.Known then
         return;
      end if;
      Walk_Branch (R, Origin.P, T);
      if not Ends_Runs (T, E) then
         return;
      end if;
      Leaves (T, M, Ok);
      if not Ok then
         return;
      end if;
      for I in 1 .. E.N - 1 loop
         Match (M, [E.Strip (I), E.Point (I), E.Alt (I),
                    Child_Centre (Objects, Facts, Predates, Safe (Objects, E.Rows (I)))], Found);
         if not Found then
            return;
         end if;
      end loop;
      Result := Closed_Route;
   end Dco_Child_Tree;

   function Head_Walk_Closes
     (Objects : Object_Row_Array; Facts : Facts_Array; Predates : Boolean; E : Ends; T : Tree) return Boolean
   with
     Pre => Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length
   is
      M     : Multiset;
      Found : Boolean;
      Row   : Maybe_Row;
      Ok    : Boolean;
   begin
      if not Ends_Runs (T, E) then
         return False;
      end if;
      Leaves (T, M, Ok);
      if not Ok then
         return False;
      end if;
      for I in 1 .. E.N - 1 loop
         Row := Safe (Objects, E.Rows (I));
         Match (M, [Primitive_Attach (Objects, Facts, Row), Child_Centre (Objects, Facts, Predates, Row), No_Point,
                    No_Point], Found);
         if not Found then
            return False;
         end if;
      end loop;
      return True;
   end Head_Walk_Closes;

   procedure Fit_Tree
     (Objects : Object_Row_Array; Facts : Facts_Array; Predates : Boolean; R : Branch; E : Ends; T : in out Tree;
      Head_Walk : out Boolean; Result : out Fidelity)
   is
      Head : Maybe_Point;
   begin
      Head_Walk := False;
      Shippable (R, E, T, Result);
      if Result = No_Fidelity then
         Dco_Child_Tree (Objects, Facts, Predates, R, E, T, Result);
      end if;
      if Result = No_Fidelity then
         Head := Primitive_Attach (Objects, Facts, Safe (Objects, E.Rows (0)));
         if Head.Known then
            Walk_Branch (R, Head.P, T);
            if Head_Walk_Closes (Objects, Facts, Predates, E, T) then
               Result := Closed_Route;
               Head_Walk := True;
            end if;
         end if;
      end if;
   end Fit_Tree;

end Lw.Wire_Fit;
