with Lw.Graph_Query; use Lw.Graph_Query;
with Lw.Graph_Ids;   use Lw.Graph_Ids;
with Lw.Geometry;    use Lw.Geometry;
with Lw.Attach;      use Lw.Attach;
with Lw.Wire_Work;   use Lw.Wire_Work;
with Lw.Sorting;
with Lw.Draw_Marks;
with Lw.Place_Heap;

package body Lw.Draw_Paint is

   Key_Offset : constant := 2 ** 62;
   Rank_Shift : constant := 2 ** 32;

   function Chrome_Rank (Class : U16) return Big is
     (if Of_Class (Class, Loop_Tunnel) or else Of_Class (Class, Case_Tunnel) then 0
      elsif Of_Class (Class, Left_Shift_Register) or else Of_Class (Class, Right_Shift_Register) then 1
      else 2);

   function Row_Below (V : U32; Count : Length) return Big with
     Post => Row_Below'Result in -1 .. Count - 1;

   function Row_Below (V : U32; Count : Length) return Big is (if Big (V) < Count then Big (V) else -1);

   type Phase is (Decoration_Phase, Wire_Phase, Structure_Phase, Selector_Phase, Wire_Terminal_Phase,
                  Wire_Object_Phase, Solid_Phase, Label_Phase);

   procedure Paint
     (Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Attach_Of  : U32_Array;
      Predates   : Boolean;
      Wires      : Wire_Row_Array;
      Ends       : Wire_End_Row_Array;
      Visible    : Flag_Array;
      Wire_Of    : U32_Array;
      Slots      : in out Draw_Slot_Array;
      Square     : in out Meeting_Array;
      Rows_A     : in out U32_Array;
      Order_A    : in out U32_Array;
      Rows_B     : in out U32_Array;
      Sort_Key   : in out U64_Array;
      Draws      : in out Draw_Row_Array;
      Made       : out Length;
      Ok         : out Boolean)
   is
      N_Depth : Length;

      function Ctx return Boolean is
        (Pool'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order)
         and then Attach_Of'First = 0 and then Attach_Of'Length = Objects'Length and then Wires'First = 0
         and then Ends'First = 0 and then Visible'First = 0 and then Visible'Length = Wires'Length
         and then Wire_Of'Length = Objects'Length and then Slots'First = 0 and then Slots'Length = Objects'Length
         and then Rows_A'First = 0 and then Rows_A'Length = Objects'Length and then Order_A'First = 0
         and then Order_A'Length = Objects'Length and then Rows_B'First = 0 and then Rows_B'Length = Objects'Length
         and then Sort_Key'First = 0 and then Sort_Key'Length = Objects'Length and then Draws'First = 0
         and then Square'First = 0);

      function Row_Rect (R : Big) return Rect is
        (if Slots (R).Rect.Known then Slots (R).Rect.Box
         elsif Objects (R).Has_Bounds /= 0 then Bounds_Of (Objects, R).Box else (0, 0, 0, 0))
      with Pre => Ctx and then Has_Row (Objects, R);

      function Neg_Area (R : Big) return Big is (-Area (Row_Rect (R)))
      with Pre => Ctx and then Has_Row (Objects, R);

      function Selects_Frame (R : Big) return Boolean is
        (Parent_Of (Objects, R) /= No_Row and then Role_Of (Objects, Parent_Of (Objects, R)) = Code (Structure_Role))
      with Pre => Ctx and then Has_Row (Objects, R);

      function Phase_Of (R : Big) return Phase with
        Pre => Ctx and then Has_Row (Objects, R)
      is
         Class : constant U16 := Class_Of (Objects, R);
         W     : U32;
      begin
         if (Slots (R).Flags and Bit (Wire_Terminal)) /= 0 then
            return Wire_Terminal_Phase;
         end if;
         if Of_Class (Class, Case_Selector_Label) then
            return (if Selects_Frame (R) then Selector_Phase else Label_Phase);
         end if;
         if Of_Class (Class, Text_Label) then
            return Label_Phase;
         end if;
         if Role_Of (Objects, R) = Code (Decoration_Role) then
            return Decoration_Phase;
         elsif Role_Of (Objects, R) = Code (Structure_Role) then
            return Structure_Phase;
         elsif Role_Of (Objects, R) = Code (Wire_Role) then
            W := Wire_Of (Wire_Of'First + R);
            return (if Of_Class (Class, Signal) and then W /= None and then Big (W) < Visible'Length
                    and then Visible (Big (W)) then Wire_Phase else Wire_Object_Phase);
         end if;
         return Solid_Phase;
      end Phase_Of;

      procedure Push (Row : Draw_Row) with
        Pre  => Ctx and then Made <= Draws'Length,
        Post => Made <= Draws'Length
      is
      begin
         if Made = Draws'Length then
            Ok := False;
            return;
         end if;
         Draws (Made) := Row;
         Made := Made + 1;
      end Push;

      function Row_Of (R : Big; Flags : U32; P : Part; Box : Rect) return Draw_Row is
        ((Object => U32 (R), Flags => Flags, Part => Code (P), Left => Box.Left, Top => Box.Top, Right => Box.Right,
          Bottom => Box.Bottom, Wire => None, Glyph => None, Target => None, Target_Left => 0, Target_Top => 0,
          Target_Right => 0, Target_Bottom => 0))
      with Pre => R in 0 .. Length'Last;

      function Draw_Of (R : Big; P : Part) return Draw_Row is (Row_Of (R, Slots (R).Flags, P, Row_Rect (R)))
      with Pre => Ctx and then Has_Row (Objects, R);

      function Depth_At (J : Big) return Big is
        (Big'Max (0, Row_Below (Rows_B (J), Objects'Length)))
      with
        Pre  => Ctx and then J in 0 .. Objects'Length - 1 and then Objects'Length > 0,
        Post => Has_Row (Objects, Depth_At'Result);

      procedure Depth_Order with
        Pre  => Ctx,
        Post => Ctx and then N_Depth <= Objects'Length
      is
         N : Length := 0;
      begin
         for R in Objects'Range loop
            pragma Loop_Invariant (N <= R);
            if Slots (R).Keep then
               Rows_A (N) := U32 (R);
               Sort_Key (Sort_Key'First + N) := U64 (Objects (R).Depth);
               N := N + 1;
            end if;
         end loop;
         Lw.Sorting.Sort (Order_A, Sort_Key, N);
         for J in 0 .. N - 1 loop
            Rows_B (J) := (if Row_Below (Order_A (J), N) >= 0 then Rows_A (Row_Below (Order_A (J), N)) else 0);
         end loop;
         N_Depth := N;
      end Depth_Order;

      function Backed (R : Big) return Boolean with
        Pre => Ctx and then Has_Row (Objects, R)
      is
         Holder : constant Maybe_Row := Parent_Of (Objects, R);
      begin
         if Has (Objects (R).Flags, Label_Hidden) or else Objects (R).Background = None or else Holder = No_Row then
            return False;
         end if;
         if Of_Class (Class_Of (Objects, Holder), Frame) then
            return True;
         end if;
         return Of_Class (Class_Of (Objects, Holder), Array_Control) and then not Has (Objects (R).Flags, Label_No_Backing);
      end Backed;

      procedure Ranked (Which : Phase; P : Part; Only_Backed : Boolean) with
        Pre  => Ctx and then N_Depth <= Objects'Length and then Made <= Draws'Length,
        Post => Ctx and then Made <= Draws'Length
      is
         N : Length := 0;
         R : Big;
         K : Big;
      begin
         for J in 0 .. N_Depth - 1 loop
            pragma Loop_Invariant (N <= J);
            R := Depth_At (J);
            if Phase_Of (R) = Which and then (not Only_Backed or else Backed (R)) then
               K := (case Which is
                       when Wire_Terminal_Phase => Chrome_Rank (Class_Of (Objects, R)) * Rank_Shift
                         + (if Slots (R).Appearance = None then 0 else Big (Slots (R).Appearance)),
                       when Wire_Object_Phase => 0,
                       when others => Neg_Area (R));
               Rows_A (N) := U32 (R);
               Sort_Key (Sort_Key'First + N) := U64 (K + Key_Offset);
               N := N + 1;
            end if;
         end loop;
         Lw.Sorting.Sort (Order_A, Sort_Key, N);
         for J in 0 .. N - 1 loop
            pragma Loop_Invariant (Made <= Draws'Length);
            if Big (Order_A (J)) < N and then Big (Rows_A (Big (Order_A (J)))) < Objects'Length then
               Push (Draw_Of (Big (Rows_A (Big (Order_A (J)))), P));
            end if;
         end loop;
      end Ranked;


      function Arrow_Target (R : Big) return Maybe_Row with
        Pre  => Ctx and then Has_Row (Objects, R),
        Post => Arrow_Target'Result = No_Row or else Has_Row (Objects, Arrow_Target'Result)
      is
         Found : Boolean;
         Oid   : U32;
         Glyph : Maybe_Row;
      begin
         First_Ref (Facts, Ref_Rows, References, R, Ref_Value (Attachment_Ref), Found, Oid);
         if not Found then
            return No_Row;
         end if;
         Glyph := Find_Near (Objects, Facts, Key, Order, R, Oid);
         if Glyph = No_Row then
            return No_Row;
         end if;
         First_Ref (Facts, Ref_Rows, References, Glyph, Ref_Value (Attached_Object_Ref), Found, Oid);
         if not Found then
            return No_Row;
         end if;
         return Find_Near (Objects, Facts, Key, Order, Glyph, Oid);
      end Arrow_Target;

      function Target_Rect (R : Big) return Maybe_Rect with
        Pre => Ctx and then Has_Row (Objects, R)
      is
         Own   : Maybe_Rect := Bounds_Of (Objects, R);
         Frame : Maybe_Rect := No_Rect;
         Owner : Maybe_Rect;
         B     : Maybe_Rect;
         Stop  : constant Big := Child_End (Objects, R);
         C     : Big := R + 1;
      begin
         if not Own.Known then
            if not Facts (R).Term_Bounds.Known then
               return No_Rect;
            end if;
            Owner := Owner_Bounds (Objects, Parent_Of (Objects, R));
            if not Owner.Known then
               return No_Rect;
            end if;
            Own := Known_Rect (Shift (Facts (R).Term_Bounds.Box, Owner.Box.Top, Owner.Box.Left));
         end if;
         if not Of_Class (Class_Of (Objects, R), Array_Control) then
            return Own;
         end if;
         while C < Stop loop
            pragma Loop_Invariant (C > R and then C < Objects'Length);
            pragma Loop_Variant (Increases => C);
            if Of_Class (Class_Of (Objects, C), Chrome_Part) then
               B := Bounds_Of (Objects, C);
               if B.Known and then B.Box.Right = Own.Box.Right and then B.Box.Bottom = Own.Box.Bottom
                 and then not (B.Box.Left <= Own.Box.Left and then B.Box.Top <= Own.Box.Top)
                 and then (not Frame.Known or else Area (B.Box) > Area (Frame.Box))
               then
                  Frame := B;
               end if;
            end if;
            C := Child_End (Objects, C);
         end loop;
         return (if Frame.Known then Frame else Own);
      end Target_Rect;

      function Captioned (R : Big) return Boolean with
        Pre => Ctx and then Has_Row (Objects, R)
      is
         Class : constant U16 := Class_Of (Objects, R);
      begin
         if Of_Class (Class, Case_Selector_Label) or else Of_Class (Class, Text_Label) then
            return True;
         end if;
         if Role_Of (Objects, R) = Code (Structure_Role) or else Role_Of (Objects, R) = Code (Node_Role) then
            return False;
         end if;
         return Objects (R).Label.Len /= 0 or else Objects (R).Short_Text /= 0
           or else (In_Diagram (Objects, R) and then Of_Class (Class, Constant_Node));
      end Captioned;

      procedure Structures_And_Glyphs with
        Pre  => Ctx and then N_Depth <= Objects'Length and then Made <= Draws'Length,
        Post => Ctx and then Made <= Draws'Length
      is
         R     : Big;
         G     : U32;
         Steps : Big;
         Frame : Maybe_Rect;
         Box   : Rect;
         Stop  : Big;
         C     : Big;
      begin
         for J in 0 .. N_Depth - 1 loop
            pragma Loop_Invariant (Made <= Draws'Length);
            R := Depth_At (J);
            if Phase_Of (R) = Structure_Phase then
               Push (Draw_Of (R, Whole));
               if Of_Class (Class_Of (Objects, R), Array_Control) then
                  Stop := Child_End (Objects, R);
                  C := R + 1;
                  while C < Stop loop
                     pragma Loop_Invariant (C > R and then C < Objects'Length and then Made <= Draws'Length);
                     pragma Loop_Variant (Increases => C);
                     if Lw.Place_Heap.Is_Wrap (Objects, R, C) then
                        Push (Row_Of (R, (Slots (R).Flags and Bit (Disabled_Flag)) or Bit (Shell_Wrap), Whole,
                                      Bounds_Of (Objects, C).Box));
                     end if;
                     C := Child_End (Objects, C);
                  end loop;
               end if;
               Frame := Bounds_Of (Objects, R);
               G := Slots (R).Glyph_Head;
               Steps := 0;
               while G /= None and then Big (G) < Objects'Length and then Steps < Objects'Length loop
                  pragma Loop_Invariant (Made <= Draws'Length);
                  pragma Loop_Variant (Increases => Steps);
                  if Frame.Known and then Facts (Big (G)).Term_Bounds.Known and then Facts (Big (G)).Term_Bmp.Known then
                     Box := Shift (Facts (Big (G)).Term_Bounds.Box, Frame.Box.Top, Frame.Box.Left);
                     declare
                        Row : Draw_Row :=
                          Row_Of (Big (G), (Slots (Big (G)).Flags and not Bit (Wire_Terminal)) or Bit (Glyph_Flag)
                                  or (Slots (R).Flags and Bit (Disabled_Flag)), Whole, Box);
                     begin
                        Row.Glyph := Facts (Big (G)).Term_Bmp.Value;
                        Push (Row);
                     end;
                  end if;
                  G := Slots (Big (G)).Glyph_Next;
                  Steps := Steps + 1;
               end loop;
            end if;
         end loop;
      end Structures_And_Glyphs;

      procedure Appearances with
        Pre  => Ctx,
        Post => Ctx
      is
         Count : U32 := 0;
         T     : Maybe_Row;
         Start : Big;
      begin
         for W in Wires'Range loop
            if Visible (W) and then Big (Wires (W).Ends_First) + Big (Wires (W).Ends_Count) <= Ends'Length then
               Start := Big (Wires (W).Ends_First);
               for K in Start .. Start + Big (Wires (W).Ends_Count) - 1 loop
                  if Ends (K).Object /= None and then Big (Ends (K).Object) < Objects'Length then
                     T := Endpoint_Terminal (Objects, Attach_Of, Big (Ends (K).Object));
                     if T /= No_Row and then (Slots (T).Flags and Bit (Wire_Terminal)) /= 0
                       and then Slots (T).Appearance = None and then Count < None - 1
                     then
                        Slots (T).Appearance := Count;
                        Count := Count + 1;
                     end if;
                  end if;
               end loop;
            end if;
         end loop;
      end Appearances;

      procedure Annotate (First : Length) with
        Pre  => Ctx and then First <= Made and then Made <= Draws'Length,
        Post => Ctx and then Made <= Draws'Length
      is
         Start  : Big;
         E      : Wire_End_Row;
         At_R   : Maybe_Rect;
         Target : Maybe_Row;
         T_Rect : Maybe_Rect;
      begin
         Lw.Draw_Marks.Clear (Square);
         for W in Wires'Range loop
            if Visible (W) and then Big (Wires (W).Ends_First) + Big (Wires (W).Ends_Count) <= Ends'Length then
               Start := Big (Wires (W).Ends_First);
               for K in Start .. Start + Big (Wires (W).Ends_Count) - 1 loop
                  E := Ends (K);
                  if E.Object /= None and then Big (E.Object) < Objects'Length and then (E.Has and Bit (Has_Anchor)) /= 0
                    and then not (Sub (E.Anchor_Right, E.Anchor_Left) <= 0 and then Sub (E.Anchor_Bottom, E.Anchor_Top) <= 0)
                  then
                     At_R := Attach_Rect (Pool, Objects, Facts, Attach_Of, Predates, Big (E.Object));
                     if At_R.Known then
                        Lw.Draw_Marks.Put (Square, At_R.Box, U32 (W), Ok);
                     end if;
                  end if;
               end loop;
            end if;
         end loop;
         for K in First .. Made - 1 loop
            if Draws (K).Part = Code (Whole) and then (Draws (K).Flags and Bit (Wire_Terminal)) /= 0 then
               Draws (K).Wire := Lw.Draw_Marks.Get
                 (Square, (Draws (K).Left, Draws (K).Top, Draws (K).Right, Draws (K).Bottom));
            elsif Draws (K).Part = Code (Arrow) and then Big (Draws (K).Object) < Objects'Length then
               Target := Arrow_Target (Big (Draws (K).Object));
               Draws (K).Target := Raw_Row (Target);
               if Target /= No_Row then
                  T_Rect := Target_Rect (Target);
                  if T_Rect.Known then
                     Draws (K).Target_Left := T_Rect.Box.Left;
                     Draws (K).Target_Top := T_Rect.Box.Top;
                     Draws (K).Target_Right := T_Rect.Box.Right;
                     Draws (K).Target_Bottom := T_Rect.Box.Bottom;
                  end if;
               end if;
            end if;
         end loop;
      end Annotate;

      procedure Panel_Rows with
        Pre  => Ctx and then Made <= Draws'Length,
        Post => Ctx and then Made <= Draws'Length
      is
         N : Length := 0;
         O : Big;
         R : Big;
      begin
         for Q in Objects'Range loop
            pragma Loop_Invariant (N <= Q);
            if Slots (Q).Panel then
               Rows_A (N) := U32 (Q);
               Sort_Key (Sort_Key'First + N) := U64 (Objects (Q).Depth);
               N := N + 1;
            end if;
         end loop;
         Lw.Sorting.Sort (Order_A, Sort_Key, N);
         for J in 0 .. N - 1 loop
            pragma Loop_Invariant (Made <= Draws'Length);
            O := Row_Below (Order_A (J), N);
            R := (if O >= 0 then Row_Below (Rows_A (O), Objects'Length) else -1);
            if R >= 0 then
               Push (Row_Of (R, (if Of_Class (Class_Of (Objects, R), Text_Label) then Bit (Label_Flag) else 0), Whole,
                             (if Objects (R).Has_Bounds /= 0 then Bounds_Of (Objects, R).Box else (0, 0, 0, 0))));
            end if;
         end loop;
      end Panel_Rows;

      R : Big;
   begin
      Made := 0;
      Ok := True;
      if Objects'Length = 0 then
         return;
      end if;
      Depth_Order;
      Appearances;
      for J in 0 .. N_Depth - 1 loop
         pragma Loop_Invariant (Made <= Draws'Length);
         R := Depth_At (J);
         if Phase_Of (R) = Decoration_Phase then
            Push (Draw_Of (R, Whole));
         end if;
      end loop;
      for W in Wires'Range loop
         pragma Loop_Invariant (Made <= Draws'Length);
         if Visible (W) and then Big (Wires (W).Object) < Objects'Length then
            Push (Draw_Of (Big (Wires (W).Object), Whole));
         end if;
      end loop;
      Structures_And_Glyphs;
      Ranked (Selector_Phase, Strip, False);
      Ranked (Wire_Terminal_Phase, Whole, False);
      Ranked (Wire_Object_Phase, Whole, False);
      Ranked (Solid_Phase, Whole, False);
      Ranked (Label_Phase, Backing, True);
      for J in 0 .. N_Depth - 1 loop
         pragma Loop_Invariant (Made <= Draws'Length);
         R := Depth_At (J);
         if Objects (R).Has_Bounds /= 0 and then Arrow_Target (R) /= No_Row then
            Push (Draw_Of (R, Arrow));
         end if;
      end loop;
      for J in 0 .. N_Depth - 1 loop
         pragma Loop_Invariant (Made <= Draws'Length);
         R := Depth_At (J);
         if Captioned (R) then
            Push (Draw_Of (R, Text_Part));
         end if;
      end loop;
      Annotate (0);
      Panel_Rows;
   end Paint;

end Lw.Draw_Paint;
