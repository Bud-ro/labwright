with Lw.Rows;        use Lw.Rows;
with Lw.Graph_Query; use Lw.Graph_Query;
with Lw.Graph_Ids;   use Lw.Graph_Ids;
with Lw.Geometry;    use Lw.Geometry;
with Lw.Attach;      use Lw.Attach;
with Lw.Wire_Build;
with Lw.Draw_Filter;

package body Lw.Draw_Marks is

   Mix : constant U64 := 16#9E37_79B9_7F4A_7C15#;
   Low_Word : constant U64 := 2 ** 32;
   Shown_Mask : constant U32 := 16#7fff_ffff#;
   Terminal_Limit : constant := 8;
   No_Error : constant String := "No Error";
   Disabled_Label : constant String := "disabled";
   Upper_First : constant U8 := Character'Pos ('A');
   Upper_Last : constant U8 := Character'Pos ('Z');
   Case_Gap : constant U8 := Character'Pos ('a') - Character'Pos ('A');

   function Word_Of (V : I32) return U64 is (U64 (Big (V) mod 2 ** 32));

   function Hash (R : Rect) return U64 is
      H : U64 := Word_Of (R.Left);
   begin
      H := H * Mix + Word_Of (R.Top);
      H := H * Mix + Word_Of (R.Right);
      H := H * Mix + Word_Of (R.Bottom);
      return H xor (H / Low_Word);
   end Hash;

   function Key_Of (R : Rect) return Meeting_Key is
     ((Space => 0, Shown => False, Box => True, V0 => R.Left, V1 => R.Top, V2 => R.Right, V3 => R.Bottom));

   procedure Clear (Table : in out Meeting_Array) is
   begin
      for K in Table'Range loop
         Table (K).Used := False;
      end loop;
   end Clear;

   procedure Put (Table : in out Meeting_Array; R : Rect; Value : U32; Ok : in out Boolean) is
      Room    : constant Big := Table'Length;
      At_Slot : Big;
      Key     : constant Meeting_Key := Key_Of (R);
   begin
      if Room = 0 then
         Ok := False;
         return;
      end if;
      At_Slot := Big (Hash (R) mod U64 (Room));
      for Probe in 1 .. Room loop
         pragma Loop_Invariant (At_Slot in 0 .. Room - 1);
         if not Table (At_Slot).Used then
            Table (At_Slot) := (Key => Key, Wire => Value, Used => True);
            return;
         end if;
         if Table (At_Slot).Key = Key then
            Table (At_Slot).Wire := Value;
            return;
         end if;
         At_Slot := (if At_Slot = Room - 1 then 0 else At_Slot + 1);
      end loop;
      Ok := False;
   end Put;

   function Get (Table : Meeting_Array; R : Rect) return U32 is
      Room    : constant Big := Table'Length;
      At_Slot : Big;
      Key     : constant Meeting_Key := Key_Of (R);
   begin
      if Room = 0 then
         return None;
      end if;
      At_Slot := Big (Hash (R) mod U64 (Room));
      for Probe in 1 .. Room loop
         pragma Loop_Invariant (At_Slot in 0 .. Room - 1);
         if not Table (At_Slot).Used then
            return None;
         end if;
         if Table (At_Slot).Key = Key then
            return Table (At_Slot).Wire;
         end if;
         At_Slot := (if At_Slot = Room - 1 then 0 else At_Slot + 1);
      end loop;
      return None;
   end Get;

   function Lower (B : U8) return U8 is (if B in Upper_First .. Upper_Last then B + Case_Gap else B);

   function Label_Is (Pool : Bytes; Objects : Object_Row_Array; R : Big; Text : String; Fold : Boolean) return Boolean
   with
     Pre => Pool'First = 0 and then Has_Row (Objects, R) and then Text'First = 1 and then Text'Length < 64
   is
      S : constant Span := Trimmed_Label (Pool, Objects, R);
   begin
      if Big (S.Len) /= Text'Length then
         return False;
      end if;
      for K in 0 .. Big (S.Len) - 1 loop
         pragma Assert (Big (S.First) + K < Pool'Length);
         if (if Fold then Lower (Pool (Big (S.First) + K)) /= Lower (U8 (Character'Pos (Text (Positive (K + 1)))))
             else Pool (Big (S.First) + K) /= U8 (Character'Pos (Text (Positive (K + 1)))))
         then
            return False;
         end if;
      end loop;
      return True;
   end Label_Is;

   function Error_Case (Pool : Bytes; Objects : Object_Row_Array; R : Big) return Boolean with
     Pre => Pool'First = 0 and then Has_Row (Objects, R)
   is
      Stop : constant Big := Child_End (Objects, R);
      C    : Big := R + 1;
   begin
      while C < Stop loop
         pragma Loop_Invariant (C > R and then C < Objects'Length);
         pragma Loop_Variant (Increases => C);
         if Of_Class (Class_Of (Objects, C), Case_Selector_Label) and then Label_Is (Pool, Objects, C, No_Error, False)
         then
            return True;
         end if;
         C := Child_End (Objects, C);
      end loop;
      return False;
   end Error_Case;

   function Shows_Disabled (Pool : Bytes; Objects : Object_Row_Array; R : Big) return Boolean with
     Pre => Pool'First = 0 and then Has_Row (Objects, R)
   is
      Stop : constant Big := Child_End (Objects, R);
      C    : Big := R + 1;
   begin
      while C < Stop loop
         pragma Loop_Invariant (C > R and then C < Objects'Length);
         pragma Loop_Variant (Increases => C);
         if Of_Class (Class_Of (Objects, C), Case_Selector_Label) then
            return Label_Is (Pool, Objects, C, Disabled_Label, True);
         end if;
         C := Child_End (Objects, C);
      end loop;
      return False;
   end Shows_Disabled;

   function Framed (Class : U16) return Boolean is
     (Of_Class (Class, Case_Structure) or else Of_Class (Class, Disable_Structure)
      or else Of_Class (Class, Event_Structure) or else Of_Class (Class, Stacked_Sequence));

   procedure Disable_Shown
     (Objects : Object_Row_Array; Facts : Facts_Array; Slots : in out Draw_Slot_Array; R : Big)
   with
     Pre => Has_Row (Objects, R) and then Facts'First = 0 and then Facts'Length = Objects'Length
       and then Slots'First = 0 and then Slots'Length = Objects'Length
   is
      Stop : constant Big := Child_End (Objects, R);
      C    : Big := R + 1;
      N    : Big := 0;
      Idx  : constant U32 := (if Facts (R).D_Idx.Known then Facts (R).D_Idx.Value else 0) and Shown_Mask;
      F    : Maybe_Row := No_Row;
   begin
      if not Framed (Class_Of (Objects, R)) then
         return;
      end if;
      while C < Stop loop
         pragma Loop_Invariant (C > R and then C < Objects'Length and then N <= C - R - 1
                                and then (F = No_Row or else Has_Row (Objects, F)));
         pragma Loop_Variant (Increases => C);
         if Of_Class (Class_Of (Objects, C), Frame) then
            if N = Big (Idx) then
               F := C;
            end if;
            N := N + 1;
         end if;
         C := Child_End (Objects, C);
      end loop;
      if F = No_Row then
         return;
      end if;
      for K in F + 1 .. Child_End (Objects, F) - 1 loop
         Slots (K).Disabled := True;
      end loop;
   end Disable_Shown;

   function Border_Class (Class : U16) return Boolean is
     (Of_Class (Class, Loop_Tunnel) or else Of_Class (Class, Case_Tunnel) or else Of_Class (Class, Sequence_Tunnel)
      or else Of_Class (Class, Sequence_Frame_Tunnel) or else Of_Class (Class, Disable_Tunnel)
      or else Of_Class (Class, Left_Shift_Register) or else Of_Class (Class, Right_Shift_Register)
      or else Of_Class (Class, Case_Selector));

   function In_Ends (Ends : Wire_End_Row_Array; W : Wire_Row) return Boolean is
     (Big (W.Ends_First) + Big (W.Ends_Count) <= Ends'Length)
   with Pre => Ends'First = 0;

   function Bit_Count (M : U16) return Natural is
      N : Natural := 0;
   begin
      for K in 0 .. 15 loop
         pragma Loop_Invariant (N <= K);
         if (M / 2 ** K) mod 2 = 1 then
            N := N + 1;
         end if;
      end loop;
      return N;
   end Bit_Count;

   procedure Borders
     (Pool : Bytes; Objects : Object_Row_Array; Facts : Facts_Array; Attach_Of : U32_Array; Predates : Boolean;
      Wires : Wire_Row_Array; Ends : Wire_End_Row_Array; Visible : Flag_Array; Slots : in out Draw_Slot_Array)
   with
     Pre => Pool'First = 0 and then Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length
       and then Attach_Of'First = 0 and then Attach_Of'Length = Objects'Length and then Wires'First = 0
       and then Ends'First = 0 and then Visible'First = 0 and then Visible'Length = Wires'Length
       and then Slots'First = 0 and then Slots'Length = Objects'Length
   is
      Known : Boolean;
      D     : U32;
      E     : Big;
      T     : Maybe_Row;
      Meets : Maybe_Rect;
      F     : U32;
      Start : Big;
   begin
      for W in Wires'Range loop
         if Visible (W) and then In_Ends (Ends, Wires (W)) and then Big (Wires (W).Object) < Objects'Length
           and then Facts (Big (Wires (W).Object)).Signal_Kind.Known
         then
            Lw.Wire_Build.Array_Dims (Facts (Big (Wires (W).Object)).Signal_Kind.Value, Known, D);
            if Known and then D < 16 then
               Start := Big (Wires (W).Ends_First);
               for K in Start .. Start + Big (Wires (W).Ends_Count) - 1 loop
                  if Ends (K).Object /= None and then Big (Ends (K).Object) < Objects'Length then
                     E := Big (Ends (K).Object);
                     if Attach_Rect (Pool, Objects, Facts, Attach_Of, Predates, E).Known then
                        T := Endpoint_Terminal (Objects, Attach_Of, E);
                        if T /= No_Row then
                           Slots (T).Dims := Slots (T).Dims or U16 (2 ** Natural (D));
                        end if;
                     end if;
                  end if;
               end loop;
            end if;
         end if;
      end loop;
      for W in Wires'Range loop
         if Visible (W) and then In_Ends (Ends, Wires (W)) then
            Start := Big (Wires (W).Ends_First);
            for K in Start .. Start + Big (Wires (W).Ends_Count) - 1 loop
               if Ends (K).Object /= None and then Big (Ends (K).Object) < Objects'Length then
                  E := Big (Ends (K).Object);
                  Meets := Attach_Rect (Pool, Objects, Facts, Attach_Of, Predates, E);
                  if Meets.Known then
                     T := Endpoint_Terminal (Objects, Attach_Of, E);
                     if T /= No_Row and then Border_Class (Class_Of (Objects, T)) then
                        F := Bit (Wire_Terminal);
                        if (Objects (T).Flags and Flag_Value (Tunnel_Hollow)) = Flag_Value (Tunnel_Hollow)
                          or else Bit_Count (Slots (T).Dims) > 1
                        then
                           F := F or Bit (Hollow);
                        end if;
                        if (Objects (T).Flags and Tunnel_Centre_Dot) = Tunnel_Centre_Dot then
                           F := F or Bit (Centre_Dot);
                        end if;
                        Slots (T).Flags := Slots (T).Flags or F;
                        Slots (T).Keep := True;
                        if not Slots (T).Rect.Known then
                           Slots (T).Rect := Meets;
                        end if;
                     end if;
                  end if;
               end if;
            end loop;
         end if;
      end loop;
   end Borders;

   function Under_Control (Objects : Object_Row_Array; R : Big) return Boolean with
     Pre => Has_Row (Objects, R)
   is
      P : Maybe_Row := Parent_Of (Objects, R);
   begin
      while P /= No_Row loop
         pragma Loop_Invariant (P in 0 .. R - 1);
         pragma Loop_Variant (Decreases => P);
         if Role_Of (Objects, P) = Code (Control_Role) then
            return True;
         end if;
         P := Parent_Of (Objects, P);
      end loop;
      return False;
   end Under_Control;

   function Panel_Drawable (Objects : Object_Row_Array; R : Big) return Boolean with
     Pre => Has_Row (Objects, R)
   is
      B     : constant Maybe_Rect := Bounds_Of (Objects, R);
      Class : constant U16 := Class_Of (Objects, R);
   begin
      if not B.Known or else Width (B.Box) <= 0 or else Width (B.Box) >= Lw.Draw_Filter.Max_Extent
        or else Height (B.Box) <= 0 or else Height (B.Box) >= Lw.Draw_Filter.Max_Extent
      then
         return False;
      end if;
      if Role_Of (Objects, R) = Code (Root_Role) then
         return False;
      end if;
      if Of_Class (Class, Text_Label) and then B.Box.Left = 0 and then B.Box.Bottom = 0 then
         return False;
      end if;
      if Of_Class (Class, Chrome_Part) then
         return False;
      end if;
      if Of_Class (Class, Numeric_Display) or else Of_Class (Class, Control_Part) or else Of_Class (Class, Terminal_Cluster)
        or else Of_Class (Class, Item_List)
      then
         return not Under_Control (Objects, R);
      end if;
      return True;
   end Panel_Drawable;

   function Structure_Above (Objects : Object_Row_Array; R : Big) return Maybe_Row with
     Pre  => Has_Row (Objects, R),
     Post => Structure_Above'Result = No_Row or else Has_Row (Objects, Structure_Above'Result)
   is
      P     : Maybe_Row := Parent_Of (Objects, R);
      Depth : Natural := 0;
   begin
      while P /= No_Row and then Role_Of (Objects, P) /= Code (Structure_Role) and then Depth < Terminal_Limit loop
         pragma Loop_Invariant (P in 0 .. R - 1);
         pragma Loop_Variant (Increases => Depth);
         P := Parent_Of (Objects, P);
         Depth := Depth + 1;
      end loop;
      if P = No_Row or else Role_Of (Objects, P) /= Code (Structure_Role) then
         return No_Row;
      end if;
      return P;
   end Structure_Above;

   procedure Glyphs
     (Objects : Object_Row_Array; Facts : Facts_Array; Dco_Of : U32_Array; Slots : in out Draw_Slot_Array;
      Taken   : in out Meeting_Array; Ok : in out Boolean)
   with
     Pre => Objects'First = 0 and then Facts'First = 0 and then Facts'Length = Objects'Length and then Dco_Of'First = 0
       and then Dco_Of'Length = Objects'Length and then Slots'First = 0 and then Slots'Length = Objects'Length
       and then Taken'First = 0
   is
      Box   : Rect;
      D     : U32;
      P     : Maybe_Row;
      Frame : Maybe_Rect;
      At_R  : Rect;
      Tail  : U32;
   begin
      Clear (Taken);
      for R in Objects'Range loop
         if (Slots (R).Flags and Bit (Wire_Terminal)) /= 0 and then Slots (R).Rect.Known then
            Put (Taken, Slots (R).Rect.Box, 1, Ok);
         end if;
      end loop;
      for R in Objects'Range loop
         if Facts (R).Term_Bounds.Known and then Facts (R).Term_Bmp.Known and then Positive_Box (Facts (R).Term_Bounds.Box)
           and then In_Diagram (Objects, R)
         then
            Box := Facts (R).Term_Bounds.Box;
            D := Dco_Of (R);
            if not (D /= None and then D /= Ambiguous and then Big (D) < Objects'Length
                    and then (Objects (Big (D)).Flags and Flag_Value (Glyph_Hidden)) = Flag_Value (Glyph_Hidden))
            then
               P := Structure_Above (Objects, R);
               if P /= No_Row and then Slots (P).Keep then
                  Frame := Bounds_Of (Objects, P);
                  if Frame.Known then
                     At_R := Shift (Box, Frame.Box.Top, Frame.Box.Left);
                     if Get (Taken, At_R) = None then
                        Slots (R).Owner := U32 (P);
                        Tail := Slots (P).Glyph_Tail;
                        if Tail = None or else Big (Tail) >= Slots'Length then
                           Slots (P).Glyph_Head := U32 (R);
                        else
                           Slots (Big (Tail)).Glyph_Next := U32 (R);
                        end if;
                        Slots (P).Glyph_Tail := U32 (R);
                     end if;
                  end if;
               end if;
            end if;
         end if;
      end loop;
   end Glyphs;

   procedure Prepare
     (Pool      : Bytes;
      Objects   : Object_Row_Array;
      Facts     : Facts_Array;
      Attach_Of : U32_Array;
      Dco_Of    : U32_Array;
      Predates  : Boolean;
      Hidden    : Flag_Array;
      Wires     : Wire_Row_Array;
      Ends      : Wire_End_Row_Array;
      Visible   : Flag_Array;
      Slots     : in out Draw_Slot_Array;
      Taken     : in out Meeting_Array;
      Ok        : out Boolean)
   is
   begin
      Ok := True;
      for R in Slots'Range loop
         Slots (R) := Blank_Draw_Slot;
      end loop;
      for R in Objects'Range loop
         if In_Diagram (Objects, R) then
            if Of_Class (Class_Of (Objects, R), Case_Structure) and then Error_Case (Pool, Objects, R) then
               Slots (R).Flags := Slots (R).Flags or Bit (Error_Case);
            end if;
            if Of_Class (Class_Of (Objects, R), Disable_Structure) and then Shows_Disabled (Pool, Objects, R) then
               Disable_Shown (Objects, Facts, Slots, R);
            end if;
         end if;
      end loop;
      for W in Wires'Range loop
         if Visible (W) and then Big (Wires (W).Object) < Slots'Length then
            Slots (Big (Wires (W).Object)).Keep := True;
         end if;
      end loop;
      Borders (Pool, Objects, Facts, Attach_Of, Predates, Wires, Ends, Visible, Slots);
      for R in Objects'Range loop
         if not In_Diagram (Objects, R) then
            Slots (R).Panel := Panel_Drawable (Objects, R);
         else
            if not Slots (R).Keep and then Lw.Draw_Filter.Drawable (Objects, Hidden, R) then
               Slots (R).Keep := True;
               if Lw.Draw_Filter.Under_Constant (Objects, R) and then not Slots (R).Rect.Known then
                  Slots (R).Rect := Body_Of (Pool, Objects, R);
               end if;
            end if;
            if Slots (R).Disabled then
               Slots (R).Flags := Slots (R).Flags or Bit (Disabled_Flag);
            end if;
         end if;
      end loop;
      Glyphs (Objects, Facts, Dco_Of, Slots, Taken, Ok);
   end Prepare;

end Lw.Draw_Marks;
