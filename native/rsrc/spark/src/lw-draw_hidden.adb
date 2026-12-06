with Lw.Graph_Ids; use Lw.Graph_Ids;
with Lw.Geometry;  use Lw.Geometry;
with Lw.Attach;    use Lw.Attach;

package body Lw.Draw_Hidden is

   Frame_Margin : constant := 8;
   Overlap_Parts : constant := 5;
   Ancestor_Limit : constant := 64;
   Far_Away : constant := 2 ** 30;
   Shown_Mask : constant U32 := 16#7fff_ffff#;

   type Box_Sum is record
      Count  : Big;
      Left   : Big;
      Top    : Big;
      Right  : Big;
      Bottom : Big;
   end record;

   function Empty_Sum return Box_Sum is ((0, Far_Away, Far_Away, -Far_Away, -Far_Away));

   procedure Hide_Subtree (Objects : Object_Row_Array; Hidden : in out Flag_Array; R : Big) with
     Pre => Has_Row (Objects, R) and then Hidden'First = 0 and then Hidden'Length = Objects'Length
   is
   begin
      for K in R .. Child_End (Objects, R) - 1 loop
         Hidden (K) := True;
      end loop;
   end Hide_Subtree;

   function Framed (Class : U16) return Boolean is
     (Of_Class (Class, Case_Structure) or else Of_Class (Class, Disable_Structure)
      or else Of_Class (Class, Event_Structure) or else Of_Class (Class, Stacked_Sequence));

   function Frame_Count (Objects : Object_Row_Array; R : Big) return Big with
     Pre  => Has_Row (Objects, R),
     Post => Frame_Count'Result in 0 .. Objects'Length
   is
      Stop : constant Big := Child_End (Objects, R);
      C    : Big := R + 1;
      N    : Big := 0;
   begin
      while C < Stop loop
         pragma Loop_Invariant (C > R and then C < Objects'Length and then N <= C - R - 1);
         pragma Loop_Variant (Increases => C);
         if Of_Class (Class_Of (Objects, C), Frame) then
            N := N + 1;
         end if;
         C := Child_End (Objects, C);
      end loop;
      return N;
   end Frame_Count;

   function Nth_Frame (Objects : Object_Row_Array; R : Big; Wanted : Big) return Maybe_Row with
     Pre  => Has_Row (Objects, R),
     Post => Nth_Frame'Result = No_Row or else Has_Row (Objects, Nth_Frame'Result)
   is
      Stop : constant Big := Child_End (Objects, R);
      C    : Big := R + 1;
      N    : Big := 0;
   begin
      while C < Stop loop
         pragma Loop_Invariant (C > R and then C < Objects'Length and then N <= C - R - 1);
         pragma Loop_Variant (Increases => C);
         if Of_Class (Class_Of (Objects, C), Frame) then
            if N = Wanted then
               return C;
            end if;
            N := N + 1;
         end if;
         C := Child_End (Objects, C);
      end loop;
      return No_Row;
   end Nth_Frame;

   procedure Hide_All_But (Objects : Object_Row_Array; Hidden : in out Flag_Array; R : Big; Kept : Big) with
     Pre => Has_Row (Objects, R) and then Hidden'First = 0 and then Hidden'Length = Objects'Length
   is
      Stop : constant Big := Child_End (Objects, R);
      C    : Big := R + 1;
      N    : Big := 0;
   begin
      while C < Stop loop
         pragma Loop_Invariant (C > R and then C < Objects'Length and then N <= C - R - 1);
         pragma Loop_Variant (Increases => C);
         if Of_Class (Class_Of (Objects, C), Frame) then
            if N /= Kept then
               Hide_Subtree (Objects, Hidden, C);
            end if;
            N := N + 1;
         end if;
         C := Child_End (Objects, C);
      end loop;
   end Hide_All_But;

   function Sum_Of (Objects : Object_Row_Array; F : Big; Box : Rect) return Box_Sum with
     Pre => Has_Row (Objects, F)
   is
      Acc : Box_Sum := Empty_Sum;
      B   : Maybe_Rect;
      Fl  : constant Big := 2 * (Big (Box.Left) - Frame_Margin);
      Fr  : constant Big := 2 * (Big (Box.Right) + Frame_Margin);
      Ft  : constant Big := 2 * (Big (Box.Top) - Frame_Margin);
      Fb  : constant Big := 2 * (Big (Box.Bottom) + Frame_Margin);
      Cx2 : Big;
      Cy2 : Big;
   begin
      for K in F .. Child_End (Objects, F) - 1 loop
         pragma Loop_Invariant (Acc.Count <= K - F and then Acc.Left in -Far_Away .. Far_Away
                                and then Acc.Top in -Far_Away .. Far_Away and then Acc.Right in -Far_Away .. Far_Away
                                and then Acc.Bottom in -Far_Away .. Far_Away);
         B := Bounds_Of (Objects, K);
         if B.Known and then Positive_Box (B.Box) then
            Cx2 := Big (B.Box.Left) + Big (B.Box.Right);
            Cy2 := Big (B.Box.Top) + Big (B.Box.Bottom);
            if Cx2 >= Fl and then Cx2 <= Fr and then Cy2 >= Ft and then Cy2 <= Fb then
               Acc.Count := Acc.Count + 1;
               Acc.Left := Big'Max (-Far_Away, Big'Min (Acc.Left, Big (B.Box.Left)));
               Acc.Top := Big'Max (-Far_Away, Big'Min (Acc.Top, Big (B.Box.Top)));
               Acc.Right := Big'Min (Far_Away, Big'Max (Acc.Right, Big (B.Box.Right)));
               Acc.Bottom := Big'Min (Far_Away, Big'Max (Acc.Bottom, Big (B.Box.Bottom)));
            end if;
         end if;
      end loop;
      return Acc;
   end Sum_Of;

   function Overlaps (One : Box_Sum; Two : Box_Sum) return Boolean with
     Pre => One.Left in -Far_Away .. Far_Away and then One.Right in -Far_Away .. Far_Away
       and then One.Top in -Far_Away .. Far_Away and then One.Bottom in -Far_Away .. Far_Away
       and then Two.Left in -Far_Away .. Far_Away and then Two.Right in -Far_Away .. Far_Away
       and then Two.Top in -Far_Away .. Far_Away and then Two.Bottom in -Far_Away .. Far_Away
   is
      Ow : constant Big := Big'Min (One.Right, Two.Right) - Big'Max (One.Left, Two.Left);
      Oh : constant Big := Big'Min (One.Bottom, Two.Bottom) - Big'Max (One.Top, Two.Top);
      A1 : Big;
      A2 : Big;
      Least : Big;
   begin
      if Ow <= 0 or else Oh <= 0 then
         return False;
      end if;
      A1 := (One.Right - One.Left) * (One.Bottom - One.Top);
      A2 := (Two.Right - Two.Left) * (Two.Bottom - Two.Top);
      Least := Big'Min (A1, A2);
      return Least > 0 and then Ow * Oh > Least / Overlap_Parts;
   end Overlaps;

   Max_Frames : constant := 1024;

   type Sum_Array is array (Big range 0 .. Max_Frames - 1) of Box_Sum;

   procedure Guess_Shown
     (Objects : Object_Row_Array; Hidden : in out Flag_Array; R : Big; Box : Rect; N : Big)
   with
     Pre => Has_Row (Objects, R) and then Hidden'First = 0 and then Hidden'Length = Objects'Length
       and then N in 2 .. Max_Frames
   is
      Sums        : Sum_Array := [others => Empty_Sum];
      F           : Maybe_Row;
      Candidates  : Big := 0;
      Single      : Big := 0;
      Overlapping : Boolean := False;
      Fullest     : Big := 0;
      First       : Boolean := True;
   begin
      for I in 0 .. N - 1 loop
         F := Nth_Frame (Objects, R, I);
         if F /= No_Row then
            Sums (I) := Sum_Of (Objects, F, Box);
         end if;
         if Sums (I).Count /= 0 then
            Candidates := Candidates + 1;
            Single := I;
         end if;
      end loop;
      if Candidates < 2 then
         Hide_All_But (Objects, Hidden, R, (if Candidates = 0 then 0 else Single));
         return;
      end if;
      for I in 0 .. N - 1 loop
         exit when Overlapping;
         if Sums (I).Count /= 0 then
            for J in I + 1 .. N - 1 loop
               if Sums (J).Count /= 0 and then Overlaps (Sums (I), Sums (J)) then
                  Overlapping := True;
                  exit;
               end if;
            end loop;
         end if;
      end loop;
      if not Overlapping then
         return;
      end if;
      for I in 0 .. N - 1 loop
         if Sums (I).Count /= 0 then
            if First or else Sums (I).Count > Sums (Fullest).Count then
               Fullest := I;
            end if;
            First := False;
         end if;
      end loop;
      Hide_All_But (Objects, Hidden, R, Fullest);
   end Guess_Shown;

   procedure Hidden_Frames (Objects : Object_Row_Array; Facts : Facts_Array; Hidden : out Flag_Array) is
      B   : Maybe_Rect;
      N   : Big;
      Idx : U32;
   begin
      Hidden := [others => False];
      for R in Objects'Range loop
         if In_Diagram (Objects, R) and then Role_Of (Objects, R) = Code (Structure_Role) then
            B := Bounds_Of (Objects, R);
            if B.Known and then Positive_Box (B.Box) then
               N := Frame_Count (Objects, R);
               if N >= 2 then
                  Idx := (if Facts (R).D_Idx.Known then Facts (R).D_Idx.Value else 0) and Shown_Mask;
                  if Framed (Class_Of (Objects, R)) and then Big (Idx) < N then
                     Hide_All_But (Objects, Hidden, R, Big (Idx));
                  elsif N <= Max_Frames then
                     Guess_Shown (Objects, Hidden, R, B.Box, N);
                  end if;
               end if;
            end if;
         end if;
      end loop;
      for R in Objects'Range loop
         if Of_Class (Class_Of (Objects, R), Xnode) and then In_Diagram (Objects, R) then
            for K in R + 1 .. Child_End (Objects, R) - 1 loop
               Hidden (K) := True;
            end loop;
         end if;
      end loop;
   end Hidden_Frames;

   function Reanchor (Objects : Object_Row_Array; Hidden : Flag_Array; E : Big) return Maybe_Rect is
      Cur   : Maybe_Row := E;
      Depth : Natural := 0;
      B     : Maybe_Rect;
   begin
      while Cur /= No_Row and then Depth < Ancestor_Limit loop
         pragma Loop_Invariant (Cur in 0 .. E);
         pragma Loop_Variant (Increases => Depth);
         if not Hidden (Cur) then
            B := Bounds_Of (Objects, Cur);
            if B.Known and then Positive_Box (B.Box) then
               return (if Parent_Of (Objects, Cur) = No_Row then No_Rect else B);
            end if;
         end if;
         Cur := Parent_Of (Objects, Cur);
         Depth := Depth + 1;
      end loop;
      return No_Rect;
   end Reanchor;

   function Visible_Box
     (Pool : Bytes; Objects : Object_Row_Array; Facts : Facts_Array; Attach_Of : U32_Array; Predates : Boolean;
      Hidden : Flag_Array; E : Big) return Maybe_Rect
   with
     Pre => Pool'First = 0 and then Has_Row (Objects, E) and then Facts'First = 0
       and then Facts'Length = Objects'Length and then Attach_Of'First = 0 and then Attach_Of'Length = Objects'Length
       and then Hidden'First = 0 and then Hidden'Length = Objects'Length
   is
      A : constant Maybe_Rect := Anchor (Pool, Objects, Predates, E);
      M : Maybe_Rect;
   begin
      if A.Known and then Positive_Box (A.Box) then
         return A;
      end if;
      M := Attach_Rect (Pool, Objects, Facts, Attach_Of, Predates, E);
      if M.Known and then Positive_Box (M.Box) then
         return M;
      end if;
      return Reanchor (Objects, Hidden, E);
   end Visible_Box;

   function In_Ends (Ends : Wire_End_Row_Array; W : Wire_Row) return Boolean is
     (Big (W.Ends_First) + Big (W.Ends_Count) <= Ends'Length)
   with Pre => Ends'First = 0;

   procedure Visible_Wires
     (Pool    : Bytes;
      Objects : Object_Row_Array;
      Facts   : Facts_Array;
      Attach_Of : U32_Array;
      Predates : Boolean;
      Hidden  : Flag_Array;
      Wires   : Wire_Row_Array;
      Ends    : Wire_End_Row_Array;
      Visible : out Flag_Array)
   is
      First    : Maybe_Rect;
      Box      : Maybe_Rect;
      Count    : Natural;
      Distinct : Boolean;
      Start    : Big;
   begin
      Visible := [others => False];
      for W in Wires'Range loop
         if In_Ends (Ends, Wires (W)) and then Big (Wires (W).Object) < Objects'Length
           and then not Hidden (Big (Wires (W).Object))
         then
            First := No_Rect;
            Count := 0;
            Distinct := False;
            Start := Big (Wires (W).Ends_First);
            for K in Start .. Start + Big (Wires (W).Ends_Count) - 1 loop
               pragma Loop_Invariant (Count <= Natural (K - Start));
               if Ends (K).Object /= None and then Big (Ends (K).Object) < Objects'Length then
                  Box := Visible_Box (Pool, Objects, Facts, Attach_Of, Predates, Hidden, Big (Ends (K).Object));
                  if Box.Known then
                     if First.Known then
                        if First.Box /= Box.Box then
                           Distinct := True;
                        end if;
                     else
                        First := Box;
                     end if;
                     Count := Count + 1;
                  end if;
               end if;
            end loop;
            Visible (W) := Count >= 2 and then Distinct;
         end if;
      end loop;
   end Visible_Wires;

   procedure Patch_Anchors
     (Pool    : Bytes;
      Objects : Object_Row_Array;
      Facts   : Facts_Array;
      Attach_Of : U32_Array;
      Predates : Boolean;
      Hidden  : Flag_Array;
      Wires   : Wire_Row_Array;
      Paths   : in out Path_Array;
      Ends    : in out Wire_End_Row_Array)
   is
      A     : Maybe_Rect;
      M     : Maybe_Rect;
      R     : Maybe_Rect;
      E     : Big;
      Start : Big;
   begin
      for W in Wires'Range loop
         if In_Ends (Ends, Wires (W)) then
            Start := Big (Wires (W).Ends_First);
            for K in Start .. Start + Big (Wires (W).Ends_Count) - 1 loop
               if Ends (K).Object /= None and then Big (Ends (K).Object) < Objects'Length then
                  E := Big (Ends (K).Object);
                  A := Anchor (Pool, Objects, Predates, E);
                  if not (A.Known and then Positive_Box (A.Box)) then
                     M := Attach_Rect (Pool, Objects, Facts, Attach_Of, Predates, E);
                     R := (if M.Known and then Positive_Box (M.Box) then M else Reanchor (Objects, Hidden, E));
                     if R.Known then
                        Ends (K).Has := Ends (K).Has or Bit (Has_Anchor);
                        Ends (K).Anchor_Left := R.Box.Left;
                        Ends (K).Anchor_Top := R.Box.Top;
                        Ends (K).Anchor_Right := R.Box.Right;
                        Ends (K).Anchor_Bottom := R.Box.Bottom;
                        Paths (W).Patched := True;
                        if K = Start then
                           Paths (W).Source_Patched := True;
                        end if;
                     else
                        Ends (K).Has := Ends (K).Has and not Bit (Has_Anchor);
                        Ends (K).Anchor_Left := 0;
                        Ends (K).Anchor_Top := 0;
                        Ends (K).Anchor_Right := 0;
                        Ends (K).Anchor_Bottom := 0;
                     end if;
                  end if;
               end if;
            end loop;
         end if;
      end loop;
   end Patch_Anchors;

end Lw.Draw_Hidden;
