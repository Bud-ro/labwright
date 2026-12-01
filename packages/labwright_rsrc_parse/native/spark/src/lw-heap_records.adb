with Lw.Octets;
with Lw.Texts;

package body Lw.Heap_Records is

   use Lw.Octets;
   use Lw.Records;
   use Lw.Tables;

   No_Default_Frame : constant U32 := 255;
   Signal_Kind_Mask : constant U32 := 16#ffff#;
   Sign_Bit_16 : constant U16 := 2 ** 15;
   Sign_Fill_16 : constant U32 := 16#ffff_0000#;

   type Attribute is
     (Attr_None,
      Attr_Type_Desc_Index,
      Attr_Obj_Flags,
      Attr_Background_Color,
      Attr_Fg_Color,
      Attr_Content_Color,
      Attr_Cosm_Color_B,
      Attr_Short_Text,
      Attr_Format_Style,
      Attr_Term_Bounds,
      Attr_Term_Bmps,
      Attr_Chrome_Color,
      Attr_Con_Num,
      Attr_Const_Value,
      Attr_Prim_Res_Id,
      Attr_D_Idx,
      Attr_Select_Default_Case,
      Attr_Compressed_Wire_Table,
      Attr_Last_Signal_Kind,
      Attr_Std_Num_Min,
      Attr_Std_Num_Max,
      Attr_Plot_Color);

   subtype Color_Attribute is Attribute with
     Static_Predicate =>
       Color_Attribute in Attr_Background_Color | Attr_Fg_Color | Attr_Content_Color | Attr_Chrome_Color;

   function Diagram_Only (Bd : Boolean; Which : Attribute) return Attribute is (if Bd then Which else Attr_None);

   function Panel_Only (Bd : Boolean; Which : Attribute) return Attribute is (if Bd then Attr_None else Which);

   function Attribute_Of (Bd : Boolean; Raw : U16) return Attribute is
     (case Raw is
        when Raw_Background_Color => Attr_Background_Color,
        when Raw_Content_Color => Attr_Content_Color,
        when Raw_Cosm_Color_B => Attr_Cosm_Color_B,
        when Raw_Fg_Color => Attr_Fg_Color,
        when Raw_Format_Style => Attr_Format_Style,
        when Raw_Obj_Flags => Attr_Obj_Flags,
        when Raw_Short_Text => Attr_Short_Text,
        when Raw_Type_Desc_Index => Attr_Type_Desc_Index,
        when Raw_Compressed_Wire_Table => Diagram_Only (Bd, Attr_Compressed_Wire_Table),
        when Raw_Const_Value => Diagram_Only (Bd, Attr_Const_Value),
        when Raw_D_Idx => Diagram_Only (Bd, Attr_D_Idx),
        when Raw_Last_Signal_Kind => Diagram_Only (Bd, Attr_Last_Signal_Kind),
        when Raw_Prim_Res_Id => Diagram_Only (Bd, Attr_Prim_Res_Id),
        when Raw_Select_Default_Case => Diagram_Only (Bd, Attr_Select_Default_Case),
        when Raw_Struct_Color => Diagram_Only (Bd, Attr_Chrome_Color),
        when Raw_Term_Bmps => Diagram_Only (Bd, Attr_Term_Bmps),
        when Raw_Term_Bounds => Diagram_Only (Bd, Attr_Term_Bounds),
        when Raw_Border_Color => Panel_Only (Bd, Attr_Chrome_Color),
        when Raw_Con_Num => Panel_Only (Bd, Attr_Con_Num),
        when Raw_Plot_Color => Panel_Only (Bd, Attr_Plot_Color),
        when Raw_Std_Num_Max => Panel_Only (Bd, Attr_Std_Num_Max),
        when Raw_Std_Num_Min => Panel_Only (Bd, Attr_Std_Num_Min),
        when others => Attr_None);

   function Has (Flags : U8; Bit : U8) return Boolean is ((Flags and Bit) /= 0);

   function Sign_Extended (Value : U16) return U32 is
     (if Value >= Sign_Bit_16 then U32 (Value) or Sign_Fill_16 else U32 (Value));

   procedure Links_Same (Earlier : Object_State; Later : Object_State; L : Link_Counts) is
   begin
      null;
   end Links_Same;

   procedure Linked_Grows (S : Object_State; Fewer : Link_Counts; More : Link_Counts) is
   begin
      null;
   end Linked_Grows;

   procedure Objects_Grow (Objects : Object_Table; Count : Offset; Fewer : Link_Counts; More : Link_Counts) is
   begin
      null;
   end Objects_Grow;

   procedure Texts_Grow (S : Object_State; Smaller : Offset; Larger : Offset) is
   begin
      null;
   end Texts_Grow;

   procedure Constants_Grow (Rows : Constant_Table; Count : Offset; Smaller : Offset; Larger : Offset) is
   begin
      null;
   end Constants_Grow;

   procedure Calls_Grow (Rows : Foreign_Call_Table; Count : Offset; Smaller : Offset; Larger : Offset) is
   begin
      null;
   end Calls_Grow;

   procedure Items_Grow (Items : Item_Table; Count : Offset; Smaller : Offset; Larger : Offset) is
   begin
      null;
   end Items_Grow;

   procedure Pool_Grow (Rows : Selector_String_Table; Count : Offset; Smaller : Offset; Larger : Offset) is
   begin
      null;
   end Pool_Grow;

   procedure Names_Grow
     (Rows : Plot_Name_Table; Count : Offset; Graphs : Offset; Smaller : Offset; Larger : Offset) is
   begin
      null;
   end Names_Grow;

   procedure Names_Widen (Rows : Plot_Name_Table; Count : Offset; Fewer : Offset; More : Offset; Used : Offset) is
   begin
      null;
   end Names_Widen;

   procedure Colors_Widen (Rows : Plot_Color_Table; Count : Offset; Fewer : Offset; More : Offset) is
   begin
      null;
   end Colors_Widen;

   procedure Refs_Grow (Refs : Ref_Table; Count : Offset; Fewer : Offset; More : Offset) is
   begin
      null;
   end Refs_Grow;

   procedure Add (Count : in out Total; Row : out Offset) is
   begin
      Row := Count;
      Count := Count + 1;
   end Add;

   function Kept_But_Detail (Earlier : Object_State; Later : Object_State) return Boolean is
     (Same_Class (Earlier, Later)
      and then Later.Payload = Earlier.Payload
      and then Later.Object.Bounds = Earlier.Object.Bounds
      and then Later.Object.Color = Earlier.Object.Color);

   function Kept_But_Color (Earlier : Object_State; Later : Object_State) return Boolean is
     (Same_Class (Earlier, Later)
      and then Later.Payload = Earlier.Payload
      and then Later.Object.Bounds = Earlier.Object.Bounds
      and then Later.Object.Detail = Earlier.Object.Detail);

   procedure Ensure_Detail (F : in out Object_State; Count : in out Total) with
     Pre  => Count < Max_Rows and then Optional_Row (F.Object.Detail, Count),
     Post =>
       Count in Count'Old .. Count'Old + 1
       and then Optional_Row (F.Object.Detail, Count)
       and then Kept_But_Detail (F'Old, F)
   is
      Row : Offset;
   begin
      if F.Object.Detail = None then
         Add (Count, Row);
         F.Object.Detail := I32 (Row);
      end if;
   end Ensure_Detail;

   procedure Ensure_Color (F : in out Object_State; Count : in out Total) with
     Pre  => Count < Max_Rows and then Optional_Row (F.Object.Color, Count),
     Post =>
       Count in Count'Old .. Count'Old + 1
       and then Optional_Row (F.Object.Color, Count)
       and then Kept_But_Color (F'Old, F)
   is
      Row : Offset;
   begin
      if F.Object.Color = None then
         Add (Count, Row);
         F.Object.Color := I32 (Row);
      end if;
   end Ensure_Color;

   procedure Add_Item
     (A       : Bytes;
      From    : Offset;
      Length  : Offset;
      Items   : in out Item_Table;
      Count   : in out Total;
      Strings : in out Bytes;
      Used    : in out Total)
   with
     Pre  =>
       Fits (A, From, Length)
       and then Count < Max_Rows
       and then Length <= Max_Walked
       and then Used <= Max_Walked - Length
       and then Items_Within (Items, Count, Used),
     Post =>
       Count = Count'Old + 1
       and then Used = Used'Old + Length
       and then Items_Within (Items, Count, Used)
       and then (for all R in 0 .. Offset'Min (Count'Old, Items'Length) - 1 => Items (R) = Items'Old (R))
   is
      Row    : constant Offset := Count;
      Before : constant Item_Table := Items with Ghost;
   begin
      if Row < Items'Length then
         Items (Row) := (Text_At => U32 (Used), Text_Len => U32 (Length));
      end if;
      Count := Count + 1;
      Texts.Put_Bytes (A, From, Length, Strings, Used);
      pragma
        Assert
          (for all R in 0 .. Offset'Min (Row, Items'Length) - 1 =>
             Items (R) = Before (R) and then Span_Within (Items (R).Text_At, Items (R).Text_Len, Used));
      pragma Assert (if Row < Items'Length then Span_Within (Items (Row).Text_At, Items (Row).Text_Len, Used));
   end Add_Item;

   procedure Add_Pooled
     (A       : Bytes;
      From    : Offset;
      Length  : Offset;
      Rows    : in out Selector_String_Table;
      Count   : in out Total;
      Strings : in out Bytes;
      Used    : in out Total)
   with
     Pre  =>
       Fits (A, From, Length)
       and then Count < Max_Rows
       and then Length <= Max_Walked
       and then Used <= Max_Walked - Length
       and then Pool_Within (Rows, Count, Used),
     Post =>
       Count = Count'Old + 1 and then Used = Used'Old + Length and then Pool_Within (Rows, Count, Used)
   is
      Row    : constant Offset := Count;
      Before : constant Selector_String_Table := Rows with Ghost;
   begin
      if Row < Rows'Length then
         Rows (Row) := (Text_At => U32 (Used), Text_Len => U32 (Length));
      end if;
      Count := Count + 1;
      Texts.Put_Bytes (A, From, Length, Strings, Used);
      pragma
        Assert
          (for all R in 0 .. Offset'Min (Row, Rows'Length) - 1 =>
             Rows (R) = Before (R) and then Span_Within (Rows (R).Text_At, Rows (R).Text_Len, Used));
      pragma Assert (if Row < Rows'Length then Span_Within (Rows (Row).Text_At, Rows (Row).Text_Len, Used));
   end Add_Pooled;

   procedure Add_Plot_Name
     (Owner  : U32;
      At_Text : Offset;
      Length : Offset;
      Rows   : in out Plot_Name_Table;
      Count  : in out Total;
      Graphs : Offset;
      Used   : Offset)
   with
     Pre  =>
       Count < Max_Rows
       and then Offset (Owner) < Graphs
       and then Used <= Max_Walked
       and then At_Text <= Used
       and then Length <= Used - At_Text
       and then Names_Within (Rows, Count, Graphs, Used),
     Post => Count = Count'Old + 1 and then Names_Within (Rows, Count, Graphs, Used)
   is
      Row    : constant Offset := Count;
      Before : constant Plot_Name_Table := Rows with Ghost;
   begin
      if Row < Rows'Length then
         Rows (Row) := (Owner => Owner, Text_At => U32 (At_Text), Text_Len => U32 (Length));
      end if;
      Count := Count + 1;
      pragma Assert (for all R in 0 .. Offset'Min (Row, Rows'Length) - 1 => Rows (R) = Before (R));
   end Add_Plot_Name;

   procedure Add_Plot_Color
     (Owner : U32; Rgb : U32; Rows : in out Plot_Color_Table; Count : in out Total; Graphs : Offset)
   with
     Pre  => Count < Max_Rows and then Offset (Owner) < Graphs and then Colors_Within (Rows, Count, Graphs),
     Post => Count = Count'Old + 1 and then Colors_Within (Rows, Count, Graphs)
   is
      Row    : constant Offset := Count;
      Before : constant Plot_Color_Table := Rows with Ghost;
   begin
      if Row < Rows'Length then
         Rows (Row) := (Owner => Owner, Rgb => Rgb);
      end if;
      Count := Count + 1;
      pragma Assert (for all R in 0 .. Offset'Min (Row, Rows'Length) - 1 => Rows (R) = Before (R));
   end Add_Plot_Color;

   procedure Texts_Kept (Earlier : Object_State; Later : Object_State; Smaller : Offset; Larger : Offset) is
   begin
      null;
   end Texts_Kept;

   procedure Call_Text
     (A       : Bytes;
      From    : Offset;
      Length  : Offset;
      Path    : Boolean;
      F       : in out Object_State;
      Strings : in out Bytes;
      Used    : in out Total)
   with
     Pre  =>
       Fits (A, From, Length)
       and then Length <= Max_Walked
       and then Used <= Max_Walked - Length
       and then F.Payload.Class = Foreign_Call_Payload
       and then Texts_Placed (F, Used),
     Post =>
       Used in Used'Old .. Used'Old + Length
       and then Same_Links (F'Old, F)
       and then F.Detail = F'Old.Detail
       and then Texts_Placed (F, Used)
   is
      At_Text : constant Offset := Used;
      Found   : Boolean;
      Put     : Offset;
   begin
      if Path then
         if not Has (F.Payload.Call.Present, Bd_Foreign_Call_Field_Library_Path) then
            Texts.Put_Path (A, From, Length, Strings, Used, Found, Put);
            if Found then
               F.Payload.Call.Library_Path_At := U32 (At_Text);
               F.Payload.Call.Library_Path_Len := U32 (Put);
               F.Payload.Call.Present := F.Payload.Call.Present or Bd_Foreign_Call_Field_Library_Path;
            end if;
         end if;
      elsif not Has (F.Payload.Call.Present, Bd_Foreign_Call_Field_Entry_Point) then
         Texts.Put_Text (A, From, Length, Strings, Used, Found, Put);
         if Found then
            F.Payload.Call.Entry_Point_At := U32 (At_Text);
            F.Payload.Call.Entry_Point_Len := U32 (Put);
            F.Payload.Call.Present := F.Payload.Call.Present or Bd_Foreign_Call_Field_Entry_Point;
         end if;
      end if;
   end Call_Text;

   procedure Read_Items
     (A       : Bytes;
      Start   : Offset;
      Length  : Offset;
      F       : in out Object_State;
      Count   : in out Total;
      Items   : in out Item_Table;
      Used    : in out Total;
      Strings : in out Bytes;
      Detail  : in out Total)
   with
     Pre  =>
       Fits (A, Start, Length)
       and then Length <= Max_Record_Length
       and then Min_Record_Bytes * Count <= Max_Walked - Length - Min_Record_Bytes
       and then Used <= Max_Walked - Length
       and then Detail < Max_Rows
       and then Optional_Row (F.Object.Detail, Detail)
       and then Items_Within (Items, Count, Used),
     Post =>
       Items_Within (Items, Count, Used)
       and then Count >= Count'Old
       and then Min_Record_Bytes * (Count - Count'Old) <= Length
       and then Used in Used'Old .. Used'Old + Length
       and then Detail in Detail'Old .. Detail'Old + 1
       and then Optional_Row (F.Object.Detail, Detail)
       and then Kept_But_Detail (F'Old, F)
   is
      Finish     : constant Offset := Start + Length;
      First_Item : constant Offset := Count;
      First_Byte : constant Offset := Used;
      I          : Offset := Start;
      Size       : Offset;
   begin
      while I < Finish loop
         pragma Loop_Invariant (I >= Start);
         pragma Loop_Invariant (Count >= First_Item and then Min_Record_Bytes * (Count - First_Item) <= I - Start);
         pragma Loop_Invariant (Used >= First_Byte and then Used - First_Byte <= I - Start);
         pragma Loop_Invariant (Items_Within (Items, Count, Used));
         pragma Loop_Invariant
           (for all R in 0 .. Offset'Min (First_Item, Items'Length) - 1 => Items (R) = Items'Loop_Entry (R));
         pragma Loop_Variant (Increases => I);
         Size := Offset (A (I));
         I := I + 1;
         if Size /= 0 then
            if Size > Finish - I or else not All_Printable (A, I, Size) then
               pragma
                 Assert
                   (for all R in 0 .. Offset'Min (First_Item, Items'Length) - 1 =>
                      Span_Within (Items (R).Text_At, Items (R).Text_Len, First_Byte));
               Count := First_Item;
               Used := First_Byte;
               return;
            end if;
            Add_Item (A, I, Size, Items, Count, Strings, Used);
            I := I + Size;
         end if;
      end loop;
      if Count = First_Item then
         return;
      end if;
      Ensure_Detail (F, Detail);
      F.Detail.Items_First := U32 (First_Item);
      F.Detail.Items_Count := U32 (Count - First_Item);
   end Read_Items;

   procedure End_Font_Runs (F : in out Object_State; First : Total; C : in out Tally) is
   begin
      if C.Text_Runs = First or else F.Detail.Text_Runs_Count /= 0 then
         C.Text_Runs := First;
      else
         Ensure_Detail (F, C.Details);
         F.Detail.Text_Runs_First := U32 (First);
         F.Detail.Text_Runs_Count := U32 (C.Text_Runs - First);
      end if;
   end End_Font_Runs;

   procedure End_Selector_Strings (F : in out Object_State; First : Total; Count : in out Total) is
   begin
      if F.Payload.Frames.Selector_Strings_Count /= 0 then
         Count := First;
      else
         F.Payload.Frames.Selector_Strings_First := U32 (First);
         F.Payload.Frames.Selector_Strings_Count := U32 (Count - First);
      end if;
   end End_Selector_Strings;

   procedure End_Selector_Ranges (F : in out Object_State; First : Total; Count : in out Total) is
   begin
      if F.Payload.Frames.Selector_Ranges_Count /= 0 then
         Count := First;
      else
         F.Payload.Frames.Selector_Ranges_First := U32 (First);
         F.Payload.Frames.Selector_Ranges_Count := U32 (Count - First);
      end if;
   end End_Selector_Ranges;

   procedure Capture_Record
     (A                : Bytes;
      K                : Cursor;
      Kind             : Capture_Kind;
      Cap              : Capture;
      F                : in out Object_State;
      Text_Runs        : in out Text_Run_Table;
      Selector_Ranges  : in out Selector_Range_Table;
      Selector_Strings : in out Selector_String_Table;
      Strings          : in out Bytes;
      C                : in out Tally;
      Consumed         : out Boolean)
   is
      Pool        : constant Boolean := Kind = Selector and then Cap.In_Pool;
      Pool_Record : constant Boolean := Pool and then A (K.P) = Lead_Record;
      Found       : constant Attr := (if Pool_Record then No_Attr else Decode (A, K.P, K.Hi));
      Has_Value   : constant Boolean := Found.Found and then Found.Has_Int;
      From        : Offset;
      To          : Offset;
   begin
      Consumed := False;
      if Pool then
         if Pool_Record then
            From := K.P + Counted_Header_Length;
            if From > K.Next or else Offset (A (K.P + Length_At)) > K.Next - From then
               return;
            end if;
            To := From + Offset (A (K.P + Length_At));
         else
            if not Has_Value then
               return;
            end if;
            if Found.Kind in Scalar_Width and then Found.Has_Flat then
               From := Found.Flat_At;
               To := From + Found.Flat_Length;
            else
               From := K.P + Pair_Length;
               To := From;
            end if;
            while From < To and then A (From) = 0 loop
               pragma Loop_Invariant (From >= K.P + Pair_Length and then From <= To and then To <= K.Next);
               pragma Loop_Variant (Increases => From);
               From := From + 1;
            end loop;
         end if;
         Add_Pooled (A, From, To - From, Selector_Strings, C.Selector_Strings, Strings, C.Strings);
         Consumed := True;
         return;
      end if;
      if not Has_Value then
         return;
      end if;
      case Kind is
         when Array_Index =>
            if Found.Raw /= Raw_Array_Elem_Value then
               return;
            end if;
            Ensure_Detail (F, C.Details);
            F.Detail.Array_Index := Found.Int;
            F.Detail.Present := F.Detail.Present or Object_Detail_Field_Array_Index;

         when Font_Runs =>
            if Cap.Entry_Row < 0 or else Found.Raw not in Raw_Font_Run_Start | Raw_Font_Run_Font_Id then
               return;
            end if;
            if Cap.Entry_Row < Text_Runs'Length then
               if Found.Raw = Raw_Font_Run_Start then
                  Text_Runs (Cap.Entry_Row).Start := Found.Int;
               else
                  Text_Runs (Cap.Entry_Row).Font_Id := Found.Int;
               end if;
            end if;

         when Selector =>
            if Cap.Entry_Row < 0 or else Found.Raw not in Raw_Selector_Low .. Raw_Selector_Frame then
               return;
            end if;
            if Cap.Entry_Row < Selector_Ranges'Length then
               case Found.Raw is
                  when Raw_Selector_Low =>
                     Selector_Ranges (Cap.Entry_Row).Low := Signed (Found.Kind, Found.Int);

                  when Raw_Selector_High =>
                     Selector_Ranges (Cap.Entry_Row).High := Signed (Found.Kind, Found.Int);

                  when Raw_Selector_Low_Bound =>
                     Selector_Ranges (Cap.Entry_Row).Low_Bound := Found.Int;

                  when Raw_Selector_High_Bound =>
                     Selector_Ranges (Cap.Entry_Row).High_Bound := Found.Int;

                  when others =>
                     Selector_Ranges (Cap.Entry_Row).Frame := Found.Int;
               end case;
            end if;
      end case;
      Consumed := True;
   end Capture_Record;

   procedure Record_Opcode
     (A          : Bytes;
      K          : Cursor;
      F          : in out Object_State;
      Bounds     : in out Bounds_Table;
      Items      : in out Item_Table;
      Plot_Names : in out Plot_Name_Table;
      Strings    : in out Bytes;
      C          : in out Tally)
   is
      Start    : constant Offset := K.P + Record_Header_Length (A, K.P);
      Length   : constant Offset := K.Next - Start;
      Opcode   : constant U8 := A (K.P + Id_At);
      At_Text  : constant Offset := C.Strings;
      Entered  : constant Object_State := F with Ghost;
      Found    : Boolean;
      Put      : Offset;
      Added    : Offset;
      Top      : U16;
      Left     : U16;
      Bottom   : U16;
      Right    : U16;
   begin
      case Opcode is
         when Opcode_Bounds =>
            if F.Object.Bounds = None and then Length = Rect_Payload_Length then
               Top := Be16 (A, Start);
               Left := Be16 (A, Start + Be16_Size);
               Bottom := Be16 (A, Start + 2 * Be16_Size);
               Right := Be16 (A, Start + 3 * Be16_Size);
               Add (C.Bounds, Added);
               F.Object.Bounds := I32 (Added);
               F.Top := F.Top + Sign_Extended (Top);
               F.Left := F.Left + Sign_Extended (Left);
               if Added < Bounds'Length then
                  Bounds (Added) :=
                    (Abs_Bounds_Top    => To_I32 (F.Top),
                     Abs_Bounds_Left   => To_I32 (F.Left),
                     Abs_Bounds_Bottom => To_I32 (F.Top + Sign_Extended (Bottom) - Sign_Extended (Top)),
                     Abs_Bounds_Right  => To_I32 (F.Left + Sign_Extended (Right) - Sign_Extended (Left)),
                     Offset            => U32 (Start - K.Lo),
                     Bounds_Top        => To_I16 (Top),
                     Bounds_Left       => To_I16 (Left),
                     Bounds_Bottom     => To_I16 (Bottom),
                     Bounds_Right      => To_I16 (Right));
               end if;
            end if;

         when Opcode_Caption =>
            if not Has (F.Detail.Present, Object_Detail_Field_Label) then
               Texts.Put_Text (A, Start, Length, Strings, C.Strings, Found, Put);
               if Found then
                  Ensure_Detail (F, C.Details);
                  F.Detail.Label_At := U32 (At_Text);
                  F.Detail.Label_Len := U32 (Put);
                  F.Detail.Label_Offset := U32 (K.P - K.Lo);
                  F.Detail.Label_Length := U32 (K.Next - K.P);
                  F.Detail.Present :=
                    F.Detail.Present or Object_Detail_Field_Label or Object_Detail_Field_Label_Record;
               end if;
            end if;

         when Opcode_Size =>
            F.Object.Term_Count := F.Object.Term_Count + 1;

         when Opcode_Format_String =>
            if not Has (F.Object.Type_Evidence, Type_Evidence_Numeric) then
               F.Object.Type_Evidence := F.Object.Type_Evidence or Type_Evidence_Numeric;
               if Texts.Has_Integer_Format (A, Start, Length) then
                  F.Object.Type_Evidence := F.Object.Type_Evidence or Type_Evidence_Integer_Format;
               end if;
            end if;

         when Opcode_String_Table =>
            F.Object.Type_Evidence := F.Object.Type_Evidence or Type_Evidence_Enum_Ring;
            if F.Detail.Items_Count = 0 then
               Read_Items (A, Start, Length, F, C.Items, Items, C.Strings, Strings, C.Details);
            end if;

         when Opcode_Description =>
            if not Has (F.Detail.Present, Object_Detail_Field_Help_Text) then
               Texts.Put_Description (A, Start, Length, Strings, C.Strings, Found, Put);
               if Found then
                  Ensure_Detail (F, C.Details);
                  F.Detail.Help_Text_At := U32 (At_Text);
                  F.Detail.Help_Text_Len := U32 (Put);
                  F.Detail.Present := F.Detail.Present or Object_Detail_Field_Help_Text;
               end if;
            end if;

         when Opcode_Path =>
            F.Object.Type_Evidence := F.Object.Type_Evidence or Type_Evidence_Path;
            if F.Payload.Class = Foreign_Call_Payload then
               Call_Text (A, Start, Length, True, F, Strings, C.Strings);
            else
               Texts_Kept (Entered, F, At_Text, C.Strings);
            end if;

         when Opcode_Symbol_Name =>
            F.Object.Type_Evidence := F.Object.Type_Evidence or Type_Evidence_Cln_Node;
            if F.Payload.Class = Foreign_Call_Payload then
               Call_Text (A, Start, Length, False, F, Strings, C.Strings);
            else
               Texts_Kept (Entered, F, At_Text, C.Strings);
            end if;

         when Opcode_Plot_Name =>
            if F.Payload.Class = Graph_Payload then
               Texts.Put_Text (A, Start, Length, Strings, C.Strings, Found, Put);
               Names_Grow (Plot_Names, C.Plot_Names, C.Graphs, At_Text, C.Strings);
               if Found then
                  Add_Plot_Name
                    (To_U32 (F.Object.Payload), At_Text, Put, Plot_Names, C.Plot_Names, C.Graphs, C.Strings);
               end if;
            end if;

         when others =>
            null;
      end case;
      if Opcode /= Opcode_Plot_Name then
         Names_Grow (Plot_Names, C.Plot_Names, C.Graphs, At_Text, C.Strings);
      end if;
      if Opcode not in Opcode_Path | Opcode_Symbol_Name then
         Texts_Kept (Entered, F, At_Text, C.Strings);
      end if;
   end Record_Opcode;

   procedure Reference (A : Bytes; K : Cursor; Owner : Row_Index; Refs : in out Ref_Table; C : in out Tally)
   is
      Wide  : Boolean;
      Added : Offset;
   begin
      if K.Hi - K.P < Reference_Length
        or else A (K.P + Reference_Item_Count_At) /= Reference_Item_Count
        or else A (K.P + Reference_Tag_At) /= Type_Tag_Oid
      then
         return;
      end if;
      Wide := (A (K.P + Reference_Oid_At) and Wide_Bit) /= 0;
      if Wide and then K.Hi - K.P < Reference_Wide_Length then
         return;
      end if;
      Add (C.Refs, Added);
      if Added < Refs'Length then
         Refs (Added) :=
           (Owner  => U32 (Owner),
            Target =>
              (if Wide then Be32 (A, K.P + Reference_Wide_Oid_At) else U32 (Be16 (A, K.P + Reference_Oid_At))),
            Kind   => Raw_Id (A (K.P), A (K.P + Id_At)));
      end if;
   end Reference;

   procedure Apply_Constant
     (A : Bytes; K : Cursor; R : Attr; F : in out Object_State; Strings : in out Bytes; C : in out Tally)
   with
     Pre  =>
       Framed (A, K)
       and then Within (C, Before (K))
       and then R.Found
       and then Inside (R, K.P, K.Hi)
       and then (if R.Has_Flat then R.Flat_At + R.Flat_Length <= K.Next)
       and then Texts_Placed (F, C.Strings),
     Post =>
       Within (C, After (K))
       and then C = (C'Old with delta Strings => C.Strings)
       and then C.Strings >= C'Old.Strings
       and then Same_Class (F'Old, F)
       and then Same_Links (F'Old, F)
       and then Texts_Placed (F, C.Strings)
   is
      At_Text : constant Offset := C.Strings;
      Put     : Offset;
   begin
      if F.Payload.Class /= Constant_Payload then
         return;
      end if;
      if R.Has_Text
        and then not Has (F.Payload.Constant_Value.Present, Bd_Constant_Field_Text)
        and then Count_Printable (A, R.Text_At, R.Text_Length) /= 0
      then
         F.Payload.Constant_Value.Present := F.Payload.Constant_Value.Present or Bd_Constant_Field_Text;
         Texts.Put_Printable (A, R.Text_At, R.Text_Length, Strings, C.Strings, Put);
         F.Payload.Constant_Value.Text_At := U32 (At_Text);
         F.Payload.Constant_Value.Text_Len := U32 (Put);
      end if;
      if Has (F.Payload.Constant_Value.Present, Bd_Constant_Field_Raw) then
         return;
      end if;
      F.Payload.Constant_Value.Scalar := (if R.Kind in Scalar_Width then 1 else 0);
      if R.Has_Flat then
         F.Payload.Constant_Value.Raw_At := U32 (R.Flat_At - K.Lo);
         F.Payload.Constant_Value.Raw_Len := U32 (R.Flat_Length);
         F.Payload.Constant_Value.Present := F.Payload.Constant_Value.Present or Bd_Constant_Field_Raw;
      end if;
   end Apply_Constant;

   subtype Object_Attribute is Attribute with
     Static_Predicate => Object_Attribute in Attr_Type_Desc_Index | Attr_Obj_Flags | Attr_Term_Bounds;

   subtype Detail_Attribute is Attribute with
     Static_Predicate =>
       Detail_Attribute in Attr_Cosm_Color_B | Attr_Short_Text | Attr_Format_Style | Attr_Term_Bmps | Attr_Con_Num;

   subtype Payload_Attribute is Attribute with
     Static_Predicate =>
       Payload_Attribute
       in Attr_Prim_Res_Id
        | Attr_D_Idx
        | Attr_Select_Default_Case
        | Attr_Compressed_Wire_Table
        | Attr_Last_Signal_Kind
        | Attr_Std_Num_Min
        | Attr_Std_Num_Max;

   procedure Apply_Object (Which : Object_Attribute; R : Attr; F : in out Object_State) with
     Inline,
     Post => Same_Links (F'Old, F) and then F.Payload = F'Old.Payload
   is
   begin
      case Which is
         when Attr_Type_Desc_Index =>
            if R.Has_Int and then not Has (F.Object.Present, Object_Field_Type_Desc_Idx) then
               F.Object.Present := F.Object.Present or Object_Field_Type_Desc_Idx;
               F.Object.Type_Desc_Idx := R.Int;
            end if;

         when Attr_Obj_Flags =>
            if R.Has_Int and then not Has (F.Object.Present, Object_Field_Obj_Flags) then
               F.Object.Present := F.Object.Present or Object_Field_Obj_Flags;
               F.Object.Obj_Flags := R.Int;
            end if;

         when Attr_Term_Bounds =>
            if R.Kind = Width_Rect and then not Has (F.Object.Present, Object_Field_Term_Bounds) then
               F.Object.Present := F.Object.Present or Object_Field_Term_Bounds;
               F.Object.Term_Bounds_Top := R.Top;
               F.Object.Term_Bounds_Left := R.Left;
               F.Object.Term_Bounds_Bottom := R.Bottom;
               F.Object.Term_Bounds_Right := R.Right;
            end if;
      end case;
   end Apply_Object;

   procedure Apply_Color (Which : Color_Attribute; R : Attr; F : in out Object_State; Count : in out Total) with
     Inline,
     Pre  => Count < Max_Rows and then Optional_Row (F.Object.Color, Count),
     Post =>
       Count in Count'Old .. Count'Old + 1
       and then Optional_Row (F.Object.Color, Count)
       and then Kept_But_Color (F'Old, F)
   is
      Bit : U8;
   begin
      if Has_Rgb (R) then
         Bit :=
           (case Which is
              when Attr_Background_Color => Object_Color_Field_Bg_Rgb,
              when Attr_Fg_Color => Object_Color_Field_Fg_Rgb,
              when Attr_Content_Color => Object_Color_Field_Content_Rgb,
              when Attr_Chrome_Color => Object_Color_Field_Chrome_Rgb);
         if not Has (F.Color.Present, Bit) then
            Ensure_Color (F, Count);
            F.Color.Present := F.Color.Present or Bit;
            case Which is
               when Attr_Background_Color =>
                  F.Color.Bg_Rgb := Rgb (R);

               when Attr_Fg_Color =>
                  F.Color.Fg_Rgb := Rgb (R);

               when Attr_Content_Color =>
                  F.Color.Content_Rgb := Rgb (R);

               when Attr_Chrome_Color =>
                  F.Color.Chrome_Rgb := Rgb (R);
            end case;
         end if;
      end if;
   end Apply_Color;

   function Flat_Room (A : Bytes; R : Attr; Used : Offset) return Boolean is
     (if R.Has_Flat
      then Fits (A, R.Flat_At, R.Flat_Length) and then R.Flat_Length <= Max_Walked and then Used <= Max_Walked - R.Flat_Length);

   procedure Apply_Detail
     (A       : Bytes;
      Which   : Detail_Attribute;
      R       : Attr;
      F       : in out Object_State;
      Strings : in out Bytes;
      Count   : in out Total;
      Used    : in out Total)
   with
     Inline,
     Pre  => Flat_Room (A, R, Used) and then Count < Max_Rows and then Optional_Row (F.Object.Detail, Count),
     Post =>
       Count in Count'Old .. Count'Old + 1
       and then Optional_Row (F.Object.Detail, Count)
       and then Kept_But_Detail (F'Old, F)
       and then Used in Used'Old .. Used'Old + (if R.Has_Flat then R.Flat_Length else 0)
   is
      At_Text : constant Offset := Used;
   begin
      case Which is
         when Attr_Cosm_Color_B =>
            if R.Has_Int
              and then F.Object.Class_Code = Class_Text_Label
              and then not Has (F.Detail.Present, Object_Detail_Field_Label_Mode_Word)
            then
               Ensure_Detail (F, Count);
               F.Detail.Present := F.Detail.Present or Object_Detail_Field_Label_Mode_Word;
               F.Detail.Label_Mode_Word := R.Int;
            end if;

         when Attr_Short_Text =>
            if R.Has_Flat
              and then R.Has_Int
              and then R.Kind in Scalar_Width
              and then All_Printable (A, R.Flat_At, R.Flat_Length)
              and then not Has (F.Detail.Present, Object_Detail_Field_Label)
            then
               Ensure_Detail (F, Count);
               Texts.Put_Bytes (A, R.Flat_At, R.Flat_Length, Strings, Used);
               F.Detail.Present := F.Detail.Present or Object_Detail_Field_Label;
               F.Detail.Label_At := U32 (At_Text);
               F.Detail.Label_Len := U32 (R.Flat_Length);
            end if;

         when Attr_Format_Style =>
            if R.Has_Flat
              and then R.Flat_Length /= 0
              and then A (R.Flat_At) = Texts.Format_Marker
              and then All_Printable (A, R.Flat_At, R.Flat_Length)
              and then not Has (F.Detail.Present, Object_Detail_Field_Display_Format)
            then
               Ensure_Detail (F, Count);
               Texts.Put_Bytes (A, R.Flat_At, R.Flat_Length, Strings, Used);
               F.Detail.Present := F.Detail.Present or Object_Detail_Field_Display_Format;
               F.Detail.Display_Format_At := U32 (At_Text);
               F.Detail.Display_Format_Len := U32 (R.Flat_Length);
            end if;

         when Attr_Term_Bmps =>
            if R.Has_Int and then not Has (F.Detail.Present, Object_Detail_Field_Term_Bmp) then
               Ensure_Detail (F, Count);
               F.Detail.Present := F.Detail.Present or Object_Detail_Field_Term_Bmp;
               F.Detail.Term_Bmp := R.Int;
            end if;

         when Attr_Con_Num =>
            if R.Has_Int
              and then F.Object.Class_Code = Fp_Class_Dco
              and then not Has (F.Detail.Present, Object_Detail_Field_Con_Num)
            then
               Ensure_Detail (F, Count);
               F.Detail.Present := F.Detail.Present or Object_Detail_Field_Con_Num;
               F.Detail.Con_Num := R.Int;
            end if;
      end case;
   end Apply_Detail;

   procedure Apply_Payload (K : Cursor; Which : Payload_Attribute; R : Attr; F : in out Object_State) with
     Inline,
     Pre  => Spanned (K) and then Inside (R, K.P, K.Hi),
     Post => Same_Links (F'Old, F) and then Same_Texts (F'Old, F)
   is
   begin
      case Which is
         when Attr_Prim_Res_Id =>
            if R.Has_Int
              and then F.Payload.Class = Primitive_Payload
              and then R.Kind = Width_U16
              and then not Has (F.Payload.Primitive.Present, Bd_Primitive_Field_Prim_Res_Id)
            then
               F.Payload.Primitive.Present := F.Payload.Primitive.Present or Bd_Primitive_Field_Prim_Res_Id;
               F.Payload.Primitive.Prim_Res_Id := U16 (R.Int and Signal_Kind_Mask);
            end if;

         when Attr_D_Idx =>
            if R.Has_Int
              and then F.Payload.Class = Frames_Payload
              and then not Has (F.Payload.Frames.Present, Bd_Frames_Field_D_Idx)
            then
               F.Payload.Frames.Present := F.Payload.Frames.Present or Bd_Frames_Field_D_Idx;
               F.Payload.Frames.D_Idx := R.Int;
            end if;

         when Attr_Select_Default_Case =>
            if R.Has_Int
              and then F.Object.Class_Code = Bd_Class_Case_Structure
              and then F.Payload.Class = Frames_Payload
              and then R.Int /= No_Default_Frame
              and then not Has (F.Payload.Frames.Present, Bd_Frames_Field_Default_Frame)
            then
               F.Payload.Frames.Present := F.Payload.Frames.Present or Bd_Frames_Field_Default_Frame;
               F.Payload.Frames.Default_Frame := R.Int;
            end if;

         when Attr_Compressed_Wire_Table =>
            if R.Has_Flat
              and then F.Payload.Class = Signal_Payload
              and then not Has (F.Payload.Signal.Present, Bd_Signal_Field_Wire_Table)
            then
               F.Payload.Signal.Present := F.Payload.Signal.Present or Bd_Signal_Field_Wire_Table;
               F.Payload.Signal.Wire_Table_At := U32 (R.Flat_At - K.Lo);
               F.Payload.Signal.Wire_Table_Len := U32 (R.Flat_Length);
            end if;

         when Attr_Last_Signal_Kind =>
            if R.Has_Int
              and then F.Payload.Class = Signal_Payload
              and then R.Int <= Signal_Kind_Mask
              and then not Has (F.Payload.Signal.Present, Bd_Signal_Field_Last_Signal_Kind)
            then
               F.Payload.Signal.Present := F.Payload.Signal.Present or Bd_Signal_Field_Last_Signal_Kind;
               F.Payload.Signal.Last_Signal_Kind := U16 (R.Int);
            end if;

         when Attr_Std_Num_Min =>
            if F.Payload.Class = Numeric_Range_Payload
              and then R.Kind = Width_F64
              and then not Has (F.Payload.Numeric.Present, Fp_Numeric_Range_Field_Min)
            then
               F.Payload.Numeric.Present := F.Payload.Numeric.Present or Fp_Numeric_Range_Field_Min;
               F.Payload.Numeric.Min_Bits := R.Float_Bits;
            end if;

         when Attr_Std_Num_Max =>
            if F.Payload.Class = Numeric_Range_Payload
              and then R.Kind = Width_F64
              and then not Has (F.Payload.Numeric.Present, Fp_Numeric_Range_Field_Max)
            then
               F.Payload.Numeric.Present := F.Payload.Numeric.Present or Fp_Numeric_Range_Field_Max;
               F.Payload.Numeric.Max_Bits := R.Float_Bits;
            end if;
      end case;
   end Apply_Payload;

   procedure Detail_Linked (Earlier : Object_State; Later : Object_State; Fewer : Link_Counts; More : Link_Counts) with
     Ghost,
     Pre  =>
       Linked (Earlier, Fewer)
       and then Covers (Fewer, More)
       and then Kept_But_Detail (Earlier, Later)
       and then Optional_Row (Later.Object.Detail, More.Details),
     Post => Linked (Later, More) and then Same_Texts (Earlier, Later)
   is
   begin
      null;
   end Detail_Linked;

   procedure Color_Linked (Earlier : Object_State; Later : Object_State; Fewer : Link_Counts; More : Link_Counts) with
     Ghost,
     Pre  =>
       Linked (Earlier, Fewer)
       and then Covers (Fewer, More)
       and then Kept_But_Color (Earlier, Later)
       and then Optional_Row (Later.Object.Color, More.Colors),
     Post => Linked (Later, More) and then Same_Texts (Earlier, Later)
   is
   begin
      null;
   end Color_Linked;

   procedure Payload_Same (Earlier : Object_State; Later : Object_State) with
     Ghost,
     Pre  => Later.Payload = Earlier.Payload,
     Post => Same_Texts (Earlier, Later)
   is
   begin
      null;
   end Payload_Same;

   procedure Apply
     (A           : Bytes;
      K           : Cursor;
      Which       : Attribute;
      R           : Attr;
      F           : in out Object_State;
      Plot_Colors : in out Plot_Color_Table;
      Strings     : in out Bytes;
      C           : in out Tally)
   with
     Pre  =>
       Framed (A, K)
       and then Within (C, Before (K))
       and then R.Found
       and then Inside (R, K.P, K.Hi)
       and then (if R.Has_Flat then R.Flat_At + R.Flat_Length <= K.Next)
       and then Linked (F, Links (C))
       and then Texts_Placed (F, C.Strings)
       and then Colors_Within (Plot_Colors, C.Plot_Colors, C.Graphs),
     Post =>
       Within (C, After (K))
       and then
         C
         = (C'Old
            with delta
              Colors      => C.Colors,
              Details     => C.Details,
              Plot_Colors => C.Plot_Colors,
              Strings     => C.Strings)
       and then C.Colors >= C'Old.Colors
       and then C.Details >= C'Old.Details
       and then C.Plot_Colors >= C'Old.Plot_Colors
       and then C.Strings >= C'Old.Strings
       and then Same_Class (F'Old, F)
       and then Linked (F, Links (C))
       and then Texts_Placed (F, C.Strings)
       and then Colors_Within (Plot_Colors, C.Plot_Colors, C.Graphs)
   is
      At_Text : constant Offset := C.Strings;
      Entered : constant Object_State := F with Ghost;
      Opened  : constant Link_Counts := Links (C) with Ghost;
   begin
      case Which is
         when Attr_None =>
            null;

         when Object_Attribute =>
            Apply_Object (Which, R, F);
            Links_Same (Entered, F, Links (C));
            Payload_Same (Entered, F);

         when Color_Attribute =>
            Apply_Color (Which, R, F, C.Colors);
            Color_Linked (Entered, F, Opened, Links (C));

         when Detail_Attribute =>
            Apply_Detail (A, Which, R, F, Strings, C.Details, C.Strings);
            Detail_Linked (Entered, F, Opened, Links (C));

         when Attr_Const_Value =>
            Apply_Constant (A, K, R, F, Strings, C);
            Links_Same (Entered, F, Links (C));

         when Payload_Attribute =>
            Apply_Payload (K, Which, R, F);
            Links_Same (Entered, F, Links (C));

         when Attr_Plot_Color =>
            if Has_Rgb (R) and then F.Payload.Class = Graph_Payload then
               Add_Plot_Color (To_U32 (F.Object.Payload), Rgb (R), Plot_Colors, C.Plot_Colors, C.Graphs);
            end if;
      end case;
      if Which /= Attr_Const_Value then
         Texts_Kept (Entered, F, At_Text, C.Strings);
      end if;
   end Apply;

   procedure Attribute_Record
     (A           : Bytes;
      K           : Cursor;
      F           : in out Object_State;
      Plot_Colors : in out Plot_Color_Table;
      Strings     : in out Bytes;
      C           : in out Tally)
   is
      Which : constant Attribute := Attribute_Of (K.Bd, Raw_Id (A (K.P), A (K.P + Id_At)));
      Found : Attr;
   begin
      if Which /= Attr_None then
         Found := Decode (A, K.P, K.Hi);
         if Found.Found then
            Apply (A, K, Which, Found, F, Plot_Colors, Strings, C);
         end if;
      end if;
   end Attribute_Record;

end Lw.Heap_Records;
