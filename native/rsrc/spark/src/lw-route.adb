package body Lw.Route is

   Escape : constant U8 := 16#ff#;
   Negative_Sign : constant U8 := 1;
   Positive_Sign : constant U8 := 0;
   Pop_Code : constant U8 := 16#03#;
   Direction_Bits : constant U8 := 16#0f#;
   Wide_Length : constant := 256;

   function Is_Direction (Code : U8) return Boolean is (Code in 16#01# | 16#02# | 16#04# | 16#08#);

   function Direction_Of (Code : U8) return Direction is
     (case Code is when 16#01# => Up, when 16#02# => Left, when 16#04# => Down, when others => Right);

   function Bit (D : Direction) return U8 is
     (case D is when Up => 16#01#, when Left => 16#02#, when Down => 16#04#, when Right => 16#08#);

   function Is_Junction (M : U8) return Boolean is (M in 16#04# .. 16#07#);

   function Junction_Shape (M : U8) return Shape is
     (case M is when 16#04# => Cross, when 16#05# => Down_Right, when 16#06# => Up_Right, when others => Up_Down)
   with Pre => Is_Junction (M);

   function Outgoing_Count (M : U8) return Natural is (if M = 16#04# then 3 else 2)
   with Pre => Is_Junction (M);

   function Outgoing (M : U8; K : Natural) return Direction is
     (case M is
        when 16#04# => (case K is when 0 => Up, when 1 => Down, when others => Right),
        when 16#05# => (if K = 0 then Down else Right),
        when 16#06# => (if K = 0 then Up else Right),
        when others => (if K = 0 then Up else Down))
   with Pre => Is_Junction (M);

   procedure Length_Tail
     (Src : Byte_Array; Start : Big; Stop : Big; Lengths : out Length_Array; N : out Point_Count; Ok : out Boolean)
   with
     Pre => Src'First = 0 and then Start >= 0 and then Start <= Stop and then Stop <= Src'Length
   is
      I : Big := Start;
      V : Big;
   begin
      Lengths := [others => 0];
      N := 0;
      Ok := False;
      while I < Stop loop
         pragma Loop_Invariant (I in Start .. Stop - 1);
         pragma Loop_Variant (Increases => I);
         V := Big (Src (I));
         I := I + 1;
         if V = Big (Escape) then
            if I + 1 >= Stop then
               return;
            end if;
            V := Big (Src (I)) * Wide_Length + Big (Src (I + 1));
            I := I + 2;
         end if;
         if N = Max_Points then
            return;
         end if;
         Lengths (N) := Run_Length (V);
         N := N + 1;
      end loop;
      Ok := True;
   end Length_Tail;

   procedure Decode_Two (Src : Byte_Array; At_Byte : Big; Len : Big; R : out Two; Ok : out Boolean) is
      Stop  : constant Big := At_Byte + Len;
      N     : Big;
      I     : Big;
      M     : U8;
      Tail  : Boolean;
   begin
      Ok := False;
      R := (Points => 0, Has_Dir => False, Dir => Right, Lengths => [others => 0], Signs => [others => 1],
            N_Lengths => 0, N_Signs => 0);
      if Len = 0 then
         return;
      end if;
      N := Big (Src (At_Byte));
      R.Points := N;
      if N = 1 then
         Ok := Len = 1;
         return;
      end if;
      if N < 2 or else Len < 2 or else not Is_Direction (Src (At_Byte + 1)) then
         return;
      end if;
      R.Dir := Direction_Of (Src (At_Byte + 1));
      R.Has_Dir := True;
      I := At_Byte + 2;
      for K in 0 .. N - 3 loop
         pragma Loop_Invariant (I = At_Byte + 2 + K and then R.N_Signs = K);
         if I >= Stop then
            return;
         end if;
         M := Src (I);
         I := I + 1;
         if M /= Positive_Sign and then M /= Negative_Sign then
            return;
         end if;
         R.Signs (K) := (if M = Positive_Sign then 1 else -1);
         R.N_Signs := R.N_Signs + 1;
      end loop;
      Length_Tail (Src, I, Stop, R.Lengths, R.N_Lengths, Tail);
      Ok := Tail and then R.N_Lengths = N - 2;
   end Decode_Two;

   function Bit_Count (V : U8) return Natural is
     ((if (V and 1) /= 0 then 1 else 0) + (if (V and 2) /= 0 then 1 else 0) + (if (V and 4) /= 0 then 1 else 0)
      + (if (V and 8) /= 0 then 1 else 0))
   with
     Post => Bit_Count'Result <= 4 and then (if V in 1 .. Direction_Bits then Bit_Count'Result >= 1);

   procedure Decode_Branch (Src : Byte_Array; At_Byte : Big; Len : Big; R : out Branch; Ok : out Boolean) is
      N       : Big;
      First   : U8;
      Pending : Big;
      M       : U8;
      Tail    : Boolean;
   begin
      Ok := False;
      R := (Points => 0, Modes => [others => 0], N_Modes => 0, Lengths => [others => 0], N_Lengths => 0);
      if Len < 2 or else Src (At_Byte + 1) /= 0 then
         return;
      end if;
      N := Big (Src (At_Byte));
      if N < 2 or else Len < 1 + N then
         return;
      end if;
      First := Src (At_Byte + 2);
      if First = 0 or else First > Direction_Bits then
         return;
      end if;
      Pending := Big (Bit_Count (First)) - 1;
      for K in 1 .. N - 2 loop
         pragma Loop_Invariant (Pending in 0 .. 1 + 2 * K);
         M := Src (At_Byte + 2 + K);
         if M /= Positive_Sign and then M /= Negative_Sign then
            if M = Pop_Code then
               if Pending = 0 then
                  return;
               end if;
               Pending := Pending - 1;
            elsif Is_Junction (M) then
               Pending := Pending + Big (Outgoing_Count (M)) - 1;
            else
               return;
            end if;
         end if;
      end loop;
      if Pending /= 0 then
         return;
      end if;
      Length_Tail (Src, At_Byte + 1 + N, At_Byte + Len, R.Lengths, R.N_Lengths, Tail);
      if not Tail or else R.N_Lengths /= N - 1 then
         return;
      end if;
      R.Points := N;
      R.N_Modes := N - 1;
      for K in 0 .. N - 2 loop
         R.Modes (K) := Src (At_Byte + 2 + K);
      end loop;
      Ok := True;
   end Decode_Branch;

   procedure Push (B : in out Bends; P : Point) with
     Post => B.N = Big'Min (B.N'Old + 1, Max_Bends)
   is
   begin
      if B.N < Max_Bends then
         B.Points (B.N) := P;
         B.N := B.N + 1;
      end if;
   end Push;

   function Step (V : I32; Len : Run_Length; S : Unit) return I32 is (Add (V, I32 (Big (Len) * Big (S))));

   procedure Walk_Bends (R : Two; Origin : Point; Out_B : in out Bends; Ok : out Boolean) is
      X     : I32 := Origin.X;
      Y     : I32 := Origin.Y;
      Horiz : Boolean;
      S     : Unit;
   begin
      Ok := False;
      if not R.Has_Dir then
         return;
      end if;
      Horiz := Horizontal (R.Dir);
      S := Dx (R.Dir) + Dy (R.Dir);
      Out_B.N := 0;
      Out_B.Closing_Step := No_Point;
      Out_B.Head_Slack := No_Point;
      Out_B.Face := No_Face;
      Push (Out_B, Origin);
      for K in 0 .. R.N_Lengths - 1 loop
         pragma Loop_Invariant (Out_B.N >= 1);
         if K > 0 then
            S := R.Signs (K - 1);
         end if;
         if Horiz then
            X := Step (X, R.Lengths (K), S);
         else
            Y := Step (Y, R.Lengths (K), S);
         end if;
         Push (Out_B, (X, Y));
         Horiz := not Horiz;
      end loop;
      Out_B.Dir := R.Dir;
      Out_B.Closing_Horizontal := Horiz;
      Out_B.Closing_Sign := (if R.N_Signs = 0 then Dx (R.Dir) + Dy (R.Dir) else R.Signs (R.N_Signs - 1));
      Ok := True;
   end Walk_Bends;

   procedure Closed (R : Two; Start : Maybe_Point; Destination : Maybe_Point; Out_B : in out Bends; Ok : out Boolean)
   is
      Tail  : Point;
      Along : I32;
   begin
      Ok := False;
      if not Start.Known or else not Destination.Known then
         return;
      end if;
      if R.Points = 1 then
         if Start.P /= Destination.P then
            return;
         end if;
         Out_B.N := 0;
         Out_B.Closing_Step := No_Point;
         Out_B.Head_Slack := No_Point;
         Out_B.Face := No_Face;
         Push (Out_B, Start.P);
         Ok := True;
         return;
      end if;
      Walk_Bends (R, Start.P, Out_B, Ok);
      if not Ok then
         return;
      end if;
      Ok := False;
      Tail := Out_B.Points (Out_B.N - 1);
      if (if Out_B.Closing_Horizontal then Tail.Y /= Destination.P.Y else Tail.X /= Destination.P.X) then
         return;
      end if;
      Along := (if Out_B.Closing_Horizontal then Sub (Destination.P.X, Tail.X) else Sub (Destination.P.Y, Tail.Y));
      if Along /= 0 and then Sign_Of (Along) /= Out_B.Closing_Sign then
         return;
      end if;
      if Along /= 0 then
         Push (Out_B, Destination.P);
      end if;
      Ok := True;
   end Closed;

   procedure Walk_Head
     (R : Two; Anchor : Point; Far : Rect; Out_B : in out Bends; Ok : out Boolean)
   with
     Post => (if Ok then Out_B.N >= 1)
   is
      S        : Unit;
      Tail     : Point;
      Terminus : Point;
      T        : I32;
      Ahead    : I32;
   begin
      Walk_Bends (R, Anchor, Out_B, Ok);
      if not Ok then
         return;
      end if;
      Ok := False;
      S := Out_B.Closing_Sign;
      Tail := Out_B.Points (Out_B.N - 1);
      if Out_B.Closing_Horizontal then
         if Tail.Y < Far.Top or else Tail.Y >= Far.Bottom then
            return;
         end if;
         T := (if S > 0 then Far.Left else Sub (Far.Right, 1));
         if Signed (Sub (T, Tail.X), S) < 0 then
            Ahead := Add (Tail.X, S);
            if Out_B.N < 2 or else Tail.X < Far.Left or else Tail.X >= Far.Right or else Ahead < Far.Left
              or else Ahead >= Far.Right
            then
               return;
            end if;
            Out_B.Closing_Step := Known_Point ((X => S, Y => 0));
            Ok := True;
            return;
         end if;
         Terminus := (X => T, Y => Tail.Y);
      else
         if Tail.X < Far.Left or else Tail.X >= Far.Right then
            return;
         end if;
         T := (if S > 0 then Far.Top else Sub (Far.Bottom, 1));
         if Signed (Sub (T, Tail.Y), S) < 0 then
            Ahead := Add (Tail.Y, S);
            if Out_B.N < 2 or else Tail.Y < Far.Top or else Tail.Y >= Far.Bottom or else Ahead < Far.Top
              or else Ahead >= Far.Bottom
            then
               return;
            end if;
            Out_B.Closing_Step := Known_Point ((X => 0, Y => S));
            Ok := True;
            return;
         end if;
         Terminus := (X => Tail.X, Y => T);
      end if;
      if Terminus /= Tail then
         Push (Out_B, Terminus);
         Out_B.Face := Tail_Face;
      end if;
      Ok := True;
   end Walk_Head;

   procedure Walk_Tail
     (R : Two; Anchor : Point; Far : Rect; Out_B : in out Bends; Ok : out Boolean)
   with
     Post => (if Ok then Out_B.N >= 1)
   is
      Last  : Point;
      Ch    : Boolean;
      S     : Unit;
      Seg0  : Unit;
      Tx    : I32;
      Ty    : I32;
      Tail  : Point;
      Slack : Boolean;
   begin
      Walk_Bends (R, (0, 0), Out_B, Ok);
      if not Ok then
         return;
      end if;
      Ok := False;
      Last := Out_B.Points (Out_B.N - 1);
      Ch := Out_B.Closing_Horizontal;
      S := Out_B.Closing_Sign;
      Seg0 := Dx (Out_B.Dir) + Dy (Out_B.Dir);
      if Horizontal (Out_B.Dir) /= Ch then
         return;
      end if;
      if Ch then
         Ty := Sub (Anchor.Y, Last.Y);
         if Ty < Far.Top or else Ty >= Far.Bottom then
            return;
         end if;
         Tx := (if Seg0 > 0 then Sub (Far.Right, 1) else Far.Left);
      else
         Tx := Sub (Anchor.X, Last.X);
         if Tx < Far.Left or else Tx >= Far.Right then
            return;
         end if;
         Ty := (if Seg0 > 0 then Sub (Far.Bottom, 1) else Far.Top);
      end if;
      for K in 0 .. Out_B.N - 1 loop
         Out_B.Points (K) := (X => Add (Out_B.Points (K).X, Tx), Y => Add (Out_B.Points (K).Y, Ty));
      end loop;
      Tail := Out_B.Points (Out_B.N - 1);
      if Ch then
         if Tail.Y /= Anchor.Y or else Signed (Sub (Anchor.X, Tail.X), S) < 0 then
            return;
         end if;
      else
         if Tail.X /= Anchor.X or else Signed (Sub (Anchor.Y, Tail.Y), S) < 0 then
            return;
         end if;
      end if;
      Slack := R.N_Lengths /= 0;
      if Slack then
         Out_B.Head_Slack := Known_Point (if Ch then (X => -Seg0, Y => 0) else (X => 0, Y => -Seg0));
      end if;
      if not Slack then
         Out_B.Face := Head_Face;
      end if;
      if Anchor /= Tail or else Slack then
         Push (Out_B, Anchor);
      end if;
      Ok := True;
   end Walk_Tail;

   procedure Walk_Anchored
     (R : Two; Anchor : Point; Anchored : Natural; Far : Rect; Out_B : in out Bends; Ok : out Boolean)
   is
   begin
      Ok := False;
      if R.Points < 2 then
         return;
      end if;
      if Anchored = 0 then
         Walk_Head (R, Anchor, Far, Out_B, Ok);
      else
         Walk_Tail (R, Anchor, Far, Out_B, Ok);
      end if;
   end Walk_Anchored;

   type Direction_List is array (0 .. 2) of Direction;

   type Pending is record
      At_Point : Point;
      Dirs     : Direction_List;
      N        : Natural range 0 .. 3;
      Next     : Natural range 0 .. 3;
   end record;

   procedure Push_Point (T : in out Tree; P : Point) is
   begin
      if T.N < Max_Tree then
         T.Points (T.N) := P;
         T.N := T.N + 1;
      end if;
   end Push_Point;

   procedure New_Run (T : in out Tree; P : Point) is
   begin
      if T.Runs <= Max_Points then
         T.Run_Starts (T.Runs) := T.N;
         T.Runs := T.Runs + 1;
      end if;
      Push_Point (T, P);
   end New_Run;

   procedure Mark (T : in out Tree; P : Point; S : Shape) is
   begin
      if T.N_Junctions < Max_Points then
         T.Junctions (T.N_Junctions) := P;
         T.Kinds (T.N_Junctions) := S;
         T.N_Junctions := T.N_Junctions + 1;
      end if;
   end Mark;

   type Stack_Array is array (Point_Slot) of Pending;

   procedure Walk_Branch (R : Branch; Start : Point; T : in out Tree) is
      Stack   : Stack_Array := [others => (At_Point => (0, 0), Dirs => [others => Right], N => 0, Next => 0)];
      Depth   : Point_Count := 0;
      Pos     : Point := Start;
      Prev    : Direction := Right;
      Dir     : Direction;
      M       : U8;
      Blocked : Direction;
      P       : Pending;
      Count   : Natural;
   begin
      T.N := 0;
      T.Runs := 0;
      T.N_Junctions := 0;
      New_Run (T, Start);
      for K in 0 .. R.N_Modes - 1 loop
         M := R.Modes (K);
         if K = 0 then
            Dir := Direction_Of (M);
            if not Is_Direction (M) then
               P := (At_Point => Pos, Dirs => [others => Right], N => 0, Next => 0);
               Count := 0;
               for D in Direction loop
                  if (M and Bit (D)) /= 0 then
                     if Count = 0 then
                        Dir := D;
                     elsif Count <= 3 then
                        P.Dirs (Count - 1) := D;
                     end if;
                     Count := Count + 1;
                  end if;
               end loop;
               P.N := (if Count >= 1 then Count - 1 else 0);
               if Depth < Max_Points then
                  Stack (Depth) := P;
                  Depth := Depth + 1;
               end if;
               Mark (T, Pos, Origin);
            end if;
         elsif M = Positive_Sign or else M = Negative_Sign then
            Dir := (if Horizontal (Prev) then (if M = Positive_Sign then Down else Up)
                    else (if M = Positive_Sign then Right else Left));
         elsif M = Pop_Code then
            while Depth > 0 and then Stack (Depth - 1).Next >= Stack (Depth - 1).N loop
               pragma Loop_Variant (Decreases => Depth);
               Depth := Depth - 1;
            end loop;
            exit when Depth = 0;
            Pos := Stack (Depth - 1).At_Point;
            New_Run (T, Pos);
            Dir := Stack (Depth - 1).Dirs (Stack (Depth - 1).Next);
            Stack (Depth - 1).Next := Stack (Depth - 1).Next + 1;
         elsif Is_Junction (M) then
            Blocked := Reverse_Of (Prev);
            P := (At_Point => Pos, Dirs => [others => Right], N => Outgoing_Count (M) - 1, Next => 0);
            Dir := (if Outgoing (M, 0) = Blocked then Left else Outgoing (M, 0));
            for Q in 1 .. Outgoing_Count (M) - 1 loop
               P.Dirs (Q - 1) := (if Outgoing (M, Q) = Blocked then Left else Outgoing (M, Q));
            end loop;
            if Depth < Max_Points then
               Stack (Depth) := P;
               Depth := Depth + 1;
            end if;
            Mark (T, Pos, Junction_Shape (M));
         else
            exit;
         end if;
         Pos := (X => Add (Pos.X, I32 (Big (Dx (Dir)) * Big (R.Lengths (K)))),
                 Y => Add (Pos.Y, I32 (Big (Dy (Dir)) * Big (R.Lengths (K)))));
         Push_Point (T, Pos);
         Prev := Dir;
      end loop;
   end Walk_Branch;

   function Shape_At (T : Tree; P : Point) return Shape is
   begin
      for K in 0 .. T.N_Junctions - 1 loop
         if T.Junctions (K) = P then
            return T.Kinds (K);
         end if;
      end loop;
      return No_Shape;
   end Shape_At;

end Lw.Route;
