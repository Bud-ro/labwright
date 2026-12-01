with Lw.Octets;
with Lw.Records;
with Lw.Texts;

package body Lw.Heap is

   use Lw.Consistency;
   use Lw.Octets;
   use Lw.Records;
   use Lw.Tables;

   Bd_Tag : constant U32 :=
     Character'Pos ('B') * 2 ** 24 + Character'Pos ('D') * 2 ** 16 + Character'Pos ('H') * 2 ** 8 + Character'Pos ('b');
   Fp_Tag : constant U32 :=
     Character'Pos ('F') * 2 ** 24 + Character'Pos ('P') * 2 ** 16 + Character'Pos ('H') * 2 ** 8 + Character'Pos ('b');

   function Tag_Word (Kind : Heap_Kind) return U32 is
     (case Kind is
        when Block_Diagram => Bd_Tag,
        when Front_Panel => Fp_Tag);

   No_Default_Frame : constant U32 := 255;
   Entry_Depth : constant := 2;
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

   Zero_Object : constant Object_Row :=
     (Oid | Offset | End_Field | Term_Count | Obj_Flags | Type_Desc_Idx | Refs_End => 0,
      Parent | Payload | Bounds | Color | Detail => None,
      Class_Code => 0,
      Term_Bounds_Top | Term_Bounds_Left | Term_Bounds_Bottom | Term_Bounds_Right => 0,
      Present | Type_Evidence => 0);

   Zero_Color : constant Object_Color_Row := (Bg_Rgb | Fg_Rgb | Content_Rgb | Chrome_Rgb => 0, Present => 0);

   Zero_Detail : constant Object_Detail_Row :=
     (Label_Offset
      | Label_Length
      | Label_At
      | Label_Len
      | Help_Text_At
      | Help_Text_Len
      | Display_Format_At
      | Display_Format_Len
      | Label_Mode_Word
      | Array_Index
      | Text_Runs_First
      | Text_Runs_Count
      | Items_First
      | Items_Count
      | Term_Bmp
      | Con_Num => 0,
      Present => 0);

   Zero_Constant : constant Bd_Constant_Row := (Raw_At | Raw_Len | Text_At | Text_Len => 0, Present | Scalar => 0);

   Zero_Frames : constant Bd_Frames_Row :=
     (D_Idx
      | Default_Frame
      | Selector_Ranges_First
      | Selector_Ranges_Count
      | Selector_Strings_First
      | Selector_Strings_Count => 0,
      Present => 0);

   Zero_Signal : constant Bd_Signal_Row :=
     (Wire_Table_At | Wire_Table_Len => 0, Last_Signal_Kind => 0, Present => 0);

   Zero_Primitive : constant Bd_Primitive_Row := (Prim_Res_Id => 0, Present => 0);

   Zero_Call : constant Bd_Foreign_Call_Row :=
     (Library_Path_At | Library_Path_Len | Entry_Point_At | Entry_Point_Len => 0, Present => 0);

   Zero_Numeric : constant Numeric_Range_Row := (Min_Bits | Max_Bits => 0, Present => 0);

   Zero_Graph : constant Fp_Graph_Row := (others => 0);

   Zero_Text_Run : constant Text_Run_Row := (others => 0);

   Zero_Selector_Range : constant Selector_Range_Row := (Low | High => 0, Low_Bound | High_Bound | Frame => 0);

   function Initial_Payload (Class : Payload_Class) return Payload_State is
     (case Class is
        when No_Payload => (Class => No_Payload),
        when Constant_Payload => (Class => Constant_Payload, Constant_Value => Zero_Constant),
        when Frames_Payload => (Class => Frames_Payload, Frames => Zero_Frames),
        when Signal_Payload => (Class => Signal_Payload, Signal => Zero_Signal),
        when Primitive_Payload => (Class => Primitive_Payload, Primitive => Zero_Primitive),
        when Foreign_Call_Payload => (Class => Foreign_Call_Payload, Call => Zero_Call),
        when Numeric_Range_Payload => (Class => Numeric_Range_Payload, Numeric => Zero_Numeric),
        when Graph_Payload => (Class => Graph_Payload, Graph => Zero_Graph))
   with Post => Initial_Payload'Result.Class = Class;

   type Capture_Kind is (Font_Runs, Array_Index, Selector);

   type Capture is record
      Live      : Boolean;
      In_Pool   : Boolean;
      Owner     : Offset;
      Base      : Offset;
      First     : Total;
      Entry_Row : Optional_Offset;
   end record;

   Idle : constant Capture :=
     (Live => False, In_Pool => False, Owner => 0, Base => 0, First => 0, Entry_Row => None);

   type Capture_Set is array (Capture_Kind) of Capture;

   function Has (Flags : U8; Bit : U8) return Boolean is ((Flags and Bit) /= 0);

   function Sign_Extended (Value : U16) return U32 is
     (if Value >= Sign_Bit_16 then U32 (Value) or Sign_Fill_16 else U32 (Value));

   procedure Add (Count : in out Total; Row : out Offset) with
     Inline,
     Pre  => Count < Max_Rows,
     Post => Row = Count'Old and then Count = Count'Old + 1
   is
   begin
      Row := Count;
      Count := Count + 1;
   end Add;

   function Same_Class (Before : Object_State; After : Object_State) return Boolean is
     (After.Payload.Class = Before.Payload.Class and then After.Object.Class_Code = Before.Object.Class_Code);

   procedure Ensure_Detail (F : in out Object_State; Count : in out Total) with
     Inline,
     Pre  => Count < Max_Rows,
     Post => Count in Count'Old .. Count'Old + 1 and then Same_Class (F'Old, F)
   is
      Row : Offset;
   begin
      if F.Object.Detail = None then
         Add (Count, Row);
         F.Object.Detail := I32 (Row);
      end if;
   end Ensure_Detail;

   procedure Ensure_Color (F : in out Object_State; Count : in out Total) with
     Inline,
     Pre  => Count < Max_Rows,
     Post => Count in Count'Old .. Count'Old + 1 and then Same_Class (F'Old, F)
   is
      Row : Offset;
   begin
      if F.Object.Color = None then
         Add (Count, Row);
         F.Object.Color := I32 (Row);
      end if;
   end Ensure_Color;

   function Items_Within (Items : Item_Table; Count : Offset; Used : Offset) return Boolean is
     (for all R in 0 .. Offset'Min (Count, Items'Length) - 1 =>
        Span_Within (Items (R).Text_At, Items (R).Text_Len, Used));

   function Pool_Within (Rows : Selector_String_Table; Count : Offset; Used : Offset) return Boolean is
     (for all R in 0 .. Offset'Min (Count, Rows'Length) - 1 => Span_Within (Rows (R).Text_At, Rows (R).Text_Len, Used));

   function Texts_Placed (Items : Item_Table; Selector_Strings : Selector_String_Table; C : Tally) return Boolean is
     (Items_Within (Items, C.Items, C.Strings) and then Pool_Within (Selector_Strings, C.Selector_Strings, C.Strings));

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

   procedure Store_Payload
     (S          : Object_State;
      Constants  : in out Constant_Table;
      Frame_Rows : in out Frames_Table;
      Signals    : in out Signal_Table;
      Primitives : in out Primitive_Table;
      Calls      : in out Foreign_Call_Table;
      Numerics   : in out Numeric_Range_Table;
      Graphs     : in out Graph_Table)
   is
      Row : Offset;
   begin
      if S.Object.Payload < 0 then
         return;
      end if;
      Row := Offset (S.Object.Payload);
      case S.Payload.Class is
         when No_Payload =>
            null;

         when Constant_Payload =>
            if Row < Constants'Length then
               Constants (Row) := S.Payload.Constant_Value;
            end if;

         when Frames_Payload =>
            if Row < Frame_Rows'Length then
               Frame_Rows (Row) := S.Payload.Frames;
            end if;

         when Signal_Payload =>
            if Row < Signals'Length then
               Signals (Row) := S.Payload.Signal;
            end if;

         when Primitive_Payload =>
            if Row < Primitives'Length then
               Primitives (Row) := S.Payload.Primitive;
            end if;

         when Foreign_Call_Payload =>
            if Row < Calls'Length then
               Calls (Row) := S.Payload.Call;
            end if;

         when Numeric_Range_Payload =>
            if Row < Numerics'Length then
               Numerics (Row) := S.Payload.Numeric;
            end if;

         when Graph_Payload =>
            if Row < Graphs'Length then
               Graphs (Row) := S.Payload.Graph;
            end if;
      end case;
   end Store_Payload;

   procedure Store_Object
     (F       : Frame;
      Objects : in out Object_Table;
      Colors  : in out Color_Table;
      Details : in out Detail_Table)
   is
   begin
      if F.Row < Objects'Length then
         Objects (F.Row) := (F.State.Object with delta Parent => F.Parent);
      end if;
      if F.State.Object.Color >= 0 and then Offset (F.State.Object.Color) < Colors'Length then
         Colors (Offset (F.State.Object.Color)) := F.State.Color;
      end if;
      if F.State.Object.Detail >= 0 and then Offset (F.State.Object.Detail) < Details'Length then
         Details (Offset (F.State.Object.Detail)) := F.State.Detail;
      end if;
   end Store_Object;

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
       and then Items_Within (Items, Count, Used),
     Post =>
       Items_Within (Items, Count, Used)
       and then Count >= Count'Old
       and then Min_Record_Bytes * (Count - Count'Old) <= Length
       and then Used in Used'Old .. Used'Old + Length
       and then Detail in Detail'Old .. Detail'Old + 1
       and then Same_Class (F'Old, F)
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

   procedure End_Font_Runs (F : in out Object_State; First : Total; Count : in out Total; Detail : in out Total)
   with
     Pre  => First <= Count and then Detail < Max_Rows,
     Post => Count <= Count'Old and then Detail in Detail'Old .. Detail'Old + 1 and then Same_Class (F'Old, F)
   is
   begin
      if Count = First or else F.Detail.Text_Runs_Count /= 0 then
         Count := First;
      else
         Ensure_Detail (F, Detail);
         F.Detail.Text_Runs_First := U32 (First);
         F.Detail.Text_Runs_Count := U32 (Count - First);
      end if;
   end End_Font_Runs;

   procedure End_Selector_Strings (F : in out Object_State; First : Total; Count : in out Total) with
     Pre  => First <= Count and then F.Payload.Class = Frames_Payload,
     Post => Count <= Count'Old and then Same_Class (F'Old, F)
   is
   begin
      if F.Payload.Frames.Selector_Strings_Count /= 0 then
         Count := First;
      else
         F.Payload.Frames.Selector_Strings_First := U32 (First);
         F.Payload.Frames.Selector_Strings_Count := U32 (Count - First);
      end if;
   end End_Selector_Strings;

   procedure End_Selector_Ranges (F : in out Object_State; First : Total; Count : in out Total) with
     Pre  => First <= Count and then F.Payload.Class = Frames_Payload,
     Post => Count <= Count'Old and then Same_Class (F'Old, F)
   is
   begin
      if F.Payload.Frames.Selector_Ranges_Count /= 0 then
         Count := First;
      else
         F.Payload.Frames.Selector_Ranges_First := U32 (First);
         F.Payload.Frames.Selector_Ranges_Count := U32 (Count - First);
      end if;
   end End_Selector_Ranges;

   procedure Walk_Heap
     (A                : Bytes;
      Lo               : Offset;
      Hi               : Offset;
      Kind             : Heap_Kind;
      Walked           : Offset;
      Stack            : in out Frame_Array;
      Objects          : in out Object_Table;
      Bounds           : in out Bounds_Table;
      Colors           : in out Color_Table;
      Details          : in out Detail_Table;
      Refs             : in out Ref_Table;
      Text_Runs        : in out Text_Run_Table;
      Items            : in out Item_Table;
      Selector_Ranges  : in out Selector_Range_Table;
      Selector_Strings : in out Selector_String_Table;
      Plot_Names       : in out Plot_Name_Table;
      Plot_Colors      : in out Plot_Color_Table;
      Constants        : in out Constant_Table;
      Frame_Rows       : in out Frames_Table;
      Signals          : in out Signal_Table;
      Primitives       : in out Primitive_Table;
      Calls            : in out Foreign_Call_Table;
      Numerics         : in out Numeric_Range_Table;
      Graphs           : in out Graph_Table;
      Strings          : in out Bytes;
      C                : in out Tally;
      Stack_Overflow   : in out Boolean)
   with
     Relaxed_Initialization => Stack,
     Pre  =>
       Stack'First = 0
       and then Lo <= Hi
       and then Hi <= A'Length
       and then Hi - Lo >= Min_Body_Length
       and then Walked <= Max_Walked
       and then Hi - Lo <= Max_Walked - Walked
       and then Within (C, Walked)
       and then Texts_Placed (Items, Selector_Strings, C),
     Post =>
       Within (C, Walked + (Hi - Lo))
       and then C.Objects >= C.Objects'Old
       and then Texts_Placed (Items, Selector_Strings, C)
       and then (if Stack'Length > (Hi - Lo) / Min_Object_Bytes then Stack_Overflow = Stack_Overflow'Old)
   is
      Bd           : constant Boolean := Kind = Block_Diagram;
      First_Object : constant Offset := C.Objects;
      P            : Offset;
      Next         : Offset := Lo + First_Record;
      Step         : Offset;
      Lead         : U8;
      Header       : Offset;
      Depth        : Offset := 0;
      Groups       : Offset := 0;
      Caps         : Capture_Set := [others => Idle];

      function Framed return Boolean is
        (Lo + First_Record <= P
         and then P < Hi
         and then Hi <= A'Length
         and then Walked <= Max_Walked
         and then Hi - Lo <= Max_Walked - Walked
         and then Next - P = Record_Length (A, P, Hi)
         and then Next - P >= Pair_Length
         and then Next <= Hi);

      function Before return Offset is (Walked + (P - Lo - First_Record)) with
        Pre => Framed;

      function After return Offset is (Walked + (Next - Lo - First_Record)) with
        Pre => Framed;

      function Ordered return Boolean is
        (Stack'First = 0
         and then Depth <= Stack'Length
         and then (for all J in 0 .. Depth - 1 => Stack (J)'Initialized)
         and then (for all J in 1 .. Depth - 1 => Stack (J - 1).Base_Groups <= Stack (J).Base_Groups)
         and then (for all J in 1 .. Depth - 1 => Stack (J - 1).Row < Stack (J).Row)
         and then
           (if Depth > 0
            then Stack (Depth - 1).Base_Groups <= Groups and then Stack (Depth - 1).Row < C.Objects)
         and then
           (for all J in 0 .. Depth - 1 =>
              Stack (J).State.Payload.Class = Payload_Of (Bd, Stack (J).State.Object.Class_Code))
         and then
           (if Caps (Selector).Live and then Caps (Selector).Owner < Depth
            then Stack (Caps (Selector).Owner).State.Object.Class_Code = Bd_Class_Case_Structure and then Bd))
      with Ghost;

      function Held (Kind : Capture_Kind) return Boolean is
        (if Caps (Kind).Live
         then
           Stack'First = 0
           and then Caps (Kind).Owner < Depth
           and then Depth <= Stack'Length
           and then Stack (Caps (Kind).Owner)'Initialized
           and then Stack (Caps (Kind).Owner).Base_Groups <= Caps (Kind).Base
           and then Caps (Kind).Base <= Groups)
      with Ghost;

      function Owned (Kind : Capture_Kind) return Boolean is
        (Held (Kind) and then (if Caps (Kind).Live then Caps (Kind).Base < Groups))
      with Ghost;

      function Firsts_Valid return Boolean is
        ((if Caps (Font_Runs).Live then Caps (Font_Runs).First <= C.Text_Runs)
         and then
           (if Caps (Selector).Live
            then
              Caps (Selector).First
              <= (if Caps (Selector).In_Pool then C.Selector_Strings else C.Selector_Ranges)));

      function Captures_Valid return Boolean is
        (Owned (Font_Runs) and then Owned (Array_Index) and then Owned (Selector) and then Firsts_Valid)
      with Ghost;

      function Placed return Boolean is (Texts_Placed (Items, Selector_Strings, C));

      function Counted (Upto : Offset) return Boolean is
        (C.Objects >= First_Object
         and then Depth <= C.Objects - First_Object
         and then Min_Object_Bytes * (C.Objects - First_Object) <= Upto - Lo - First_Record);

      function Roomy return Boolean is (Stack'Length > (Hi - Lo) / Min_Object_Bytes);

      procedure Open_Object with
        Pre  =>
          Placed
          and then Framed
          and then Header in Header_Length_Narrow | Header_Length_Wide
          and then Header <= Hi - P
          and then Next - P >= Header_Length_Narrow
          and then Within (C, Before)
          and then Ordered
          and then Captures_Valid
          and then Counted (P),
        Post =>
          Placed
          and then Within (C, After)
          and then Ordered
          and then Captures_Valid
          and then Counted (Next)
          and then (if Roomy then Stack_Overflow = Stack_Overflow'Old)
      is
         Class       : constant U16 := Be16 (A, P + Header_Kind_At);
         Oid         : constant U32 :=
           (if Header = Header_Length_Wide
            then Be32 (A, P + Header_Wide_Oid_At)
            else U32 (Be16 (A, P + Header_Oid_At)));
         Payload     : constant Payload_Class := Payload_Of (Bd, Class);
         Object_Row  : Offset;
         Payload_Row : Offset := 0;
         Parent      : I32 := None;
         Top         : U32 := 0;
         Left        : U32 := 0;
      begin
         if Depth >= Stack'Length then
            Stack_Overflow := True;
            return;
         end if;
         Add (C.Objects, Object_Row);
         case Payload is
            when No_Payload =>
               null;

            when Constant_Payload =>
               Add (C.Constants, Payload_Row);

            when Frames_Payload =>
               Add (C.Frame_Rows, Payload_Row);

            when Signal_Payload =>
               Add (C.Signals, Payload_Row);

            when Primitive_Payload =>
               Add (C.Primitives, Payload_Row);

            when Foreign_Call_Payload =>
               Add (C.Calls, Payload_Row);

            when Numeric_Range_Payload =>
               Add (C.Numerics, Payload_Row);

            when Graph_Payload =>
               Add (C.Graphs, Payload_Row);
         end case;
         if Depth > 0 then
            Parent := I32 (Stack (Depth - 1).Row);
            Top := Stack (Depth - 1).State.Top;
            Left := Stack (Depth - 1).State.Left;
         end if;
         Stack (Depth) :=
           (Row         => Object_Row,
            Parent      => Parent,
            Base_Groups => Groups,
            State       =>
              (Object  =>
                 (Zero_Object
                  with delta
                    Oid        => Oid,
                    Class_Code => Class,
                    Offset     => U32 (P - Lo),
                    Payload    => (if Payload = No_Payload then None else I32 (Payload_Row))),
               Color   => Zero_Color,
               Detail  => Zero_Detail,
               Payload => Initial_Payload (Payload),
               Top     => Top,
               Left    => Left));
         Depth := Depth + 1;
      end Open_Object;

      procedure Open_Group with
        Pre  =>
          Placed
          and then Framed
          and then Within (C, Before)
          and then Ordered
          and then Captures_Valid
          and then Groups <= P - Lo,
        Post =>
          Placed
          and then Within (C, After)
          and then Ordered
          and then Captures_Valid
          and then Groups <= Next - Lo
          and then C.Objects = C.Objects'Old
      is
         Tag     : constant U8 := A (P + Id_At);
         Class   : U16;
         Chosen  : Capture_Kind;
         In_Pool : Boolean := False;
         Entered : Offset;
      begin
         Groups := Groups + 1;
         pragma Assert (Owned (Font_Runs));
         pragma Assert (Owned (Array_Index));
         pragma Assert (Owned (Selector));
         if Tag = Group_Entry then
            if Caps (Font_Runs).Live and then Groups - Caps (Font_Runs).Base = Entry_Depth then
               Add (C.Text_Runs, Entered);
               if Entered < Text_Runs'Length then
                  Text_Runs (Entered) := Zero_Text_Run;
               end if;
               Caps (Font_Runs).Entry_Row := Entered;
            end if;
            if Caps (Selector).Live
              and then not Caps (Selector).In_Pool
              and then Groups - Caps (Selector).Base = Entry_Depth
            then
               Add (C.Selector_Ranges, Entered);
               if Entered < Selector_Ranges'Length then
                  Selector_Ranges (Entered) := Zero_Selector_Range;
               end if;
               Caps (Selector).Entry_Row := Entered;
            end if;
         end if;
         if Depth = 0 then
            return;
         end if;
         Class := Stack (Depth - 1).State.Object.Class_Code;
         if Tag = Group_Font_Run_List then
            Chosen := Font_Runs;
         elsif Bd
           and then Class = Bd_Class_Case_Structure
           and then Tag in Group_Selector_Range_List | Group_Selector_Range_List_Alt | Group_Selector_String_Pool
         then
            Chosen := Selector;
            In_Pool := Tag = Group_Selector_String_Pool;
         elsif Bd and then Tag = Group_Array_Index and then Class = Bd_Class_Array then
            Chosen := Array_Index;
         else
            return;
         end if;
         if Caps (Chosen).Live then
            return;
         end if;
         pragma Assert (Owned (Font_Runs) and then Owned (Array_Index) and then Owned (Selector));
         pragma Assert (Stack (Depth - 1)'Initialized and then Stack (Depth - 1).Base_Groups <= Groups - 1);
         Caps (Chosen) :=
           (Live      => True,
            In_Pool   => In_Pool,
            Owner     => Depth - 1,
            Base      => Groups - 1,
            First     =>
              (case Chosen is
                 when Font_Runs => C.Text_Runs,
                 when Array_Index => C.Selector_Ranges,
                 when Selector => (if In_Pool then C.Selector_Strings else C.Selector_Ranges)),
            Entry_Row => None);
      end Open_Group;

      procedure Close_Object with
        Pre  =>
          Placed
          and then Framed
          and then Ordered
          and then Captures_Valid
          and then Depth > 0
          and then Groups = Stack (Depth - 1).Base_Groups,
        Post => Placed and then Ordered and then Captures_Valid and then Depth = Depth'Old - 1
      is
      begin
         Stack (Depth - 1).State.Object.End_Field := U32 (Next - Lo);
         Store_Object (Stack (Depth - 1), Objects, Colors, Details);
         Store_Payload (Stack (Depth - 1).State, Constants, Frame_Rows, Signals, Primitives, Calls, Numerics, Graphs);
         Depth := Depth - 1;
      end Close_Object;

      procedure Finish_Font_Runs with
        Pre  =>
          Placed
          and then Ordered
          and then Held (Font_Runs)
          and then Held (Array_Index)
          and then Held (Selector)
          and then Firsts_Valid
          and then C.Details < Max_Rows,
        Post =>
          Placed
          and then Ordered
          and then Owned (Font_Runs)
          and then Held (Array_Index)
          and then Held (Selector)
          and then Firsts_Valid
          and then Caps (Array_Index) = Caps (Array_Index)'Old
          and then Caps (Selector) = Caps (Selector)'Old
          and then C.Details in C.Details'Old .. C.Details'Old + 1
          and then C.Text_Runs <= C.Text_Runs'Old
          and then C = (C'Old with delta Details => C.Details, Text_Runs => C.Text_Runs)
      is
      begin
         if not Caps (Font_Runs).Live then
            return;
         end if;
         if Groups - Caps (Font_Runs).Base = 1 then
            Caps (Font_Runs).Entry_Row := None;
         end if;
         if Groups = Caps (Font_Runs).Base then
            Caps (Font_Runs).Live := False;
            End_Font_Runs (Stack (Caps (Font_Runs).Owner).State, Caps (Font_Runs).First, C.Text_Runs, C.Details);
         end if;
      end Finish_Font_Runs;

      procedure Finish_Selector with
        Pre  =>
          Placed
          and then Ordered
          and then Held (Font_Runs)
          and then Held (Array_Index)
          and then Held (Selector)
          and then Firsts_Valid,
        Post =>
          Placed
          and then Ordered
          and then Owned (Selector)
          and then Held (Array_Index)
          and then Held (Font_Runs)
          and then Firsts_Valid
          and then Caps (Array_Index) = Caps (Array_Index)'Old
          and then Caps (Font_Runs) = Caps (Font_Runs)'Old
          and then C.Selector_Strings <= C.Selector_Strings'Old
          and then C.Selector_Ranges <= C.Selector_Ranges'Old
          and then
            C
            = (C'Old with delta Selector_Strings => C.Selector_Strings, Selector_Ranges => C.Selector_Ranges)
      is
      begin
         if not Caps (Selector).Live then
            return;
         end if;
         if Groups - Caps (Selector).Base = 1 then
            Caps (Selector).Entry_Row := None;
         end if;
         if Groups = Caps (Selector).Base then
            Caps (Selector).Live := False;
            if Caps (Selector).In_Pool then
               End_Selector_Strings (Stack (Caps (Selector).Owner).State, Caps (Selector).First, C.Selector_Strings);
            else
               End_Selector_Ranges (Stack (Caps (Selector).Owner).State, Caps (Selector).First, C.Selector_Ranges);
            end if;
         end if;
      end Finish_Selector;

      procedure Close_Group with
        Pre  =>
          Placed
          and then Framed
          and then Within (C, Before)
          and then Ordered
          and then Captures_Valid
          and then Groups > 0
          and then (if Depth > 0 then Groups /= Stack (Depth - 1).Base_Groups),
        Post =>
          Placed
          and then Within (C, After)
          and then Ordered
          and then Captures_Valid
          and then Groups = Groups'Old - 1
          and then C.Objects = C.Objects'Old
      is
      begin
         Groups := Groups - 1;
         if Caps (Array_Index).Live and then Groups = Caps (Array_Index).Base then
            Caps (Array_Index).Live := False;
         end if;
         Finish_Font_Runs;
         Finish_Selector;
      end Close_Group;

      procedure Close_Scope with
        Pre  =>
          Placed
          and then Framed
          and then Within (C, Before)
          and then Ordered
          and then Captures_Valid
          and then Groups <= P - Lo,
        Post =>
          Placed
          and then Within (C, After)
          and then Ordered
          and then Captures_Valid
          and then Groups <= Next - Lo
          and then C.Objects = C.Objects'Old
          and then Depth <= Depth'Old
      is
      begin
         if Depth > 0 and then Groups = Stack (Depth - 1).Base_Groups then
            Close_Object;
         elsif Groups > 0 then
            Close_Group;
         end if;
      end Close_Scope;

      procedure Capture_Record (Kind : Capture_Kind; F : in out Object_State; Consumed : out Boolean) with
        Pre  => Placed and then Framed and then Within (C, Before),
        Post =>
          Placed
          and then Within (C, After)
          and then (if not Consumed then C = C'Old)
          and then C.Objects = C.Objects'Old
          and then C.Text_Runs = C.Text_Runs'Old
          and then C.Selector_Ranges = C.Selector_Ranges'Old
          and then C.Selector_Strings >= C.Selector_Strings'Old
          and then Same_Class (F'Old, F)
      is
         Cap         : constant Capture := Caps (Kind);
         Pool        : constant Boolean := Kind = Selector and then Cap.In_Pool;
         Pool_Record : constant Boolean := Pool and then A (P) = Lead_Record;
         Found       : constant Attr := (if Pool_Record then No_Attr else Decode (A, P, Hi));
         Has_Value   : constant Boolean := Found.Found and then Found.Has_Int;
         From        : Offset;
         To          : Offset;
      begin
         Consumed := False;
         if Pool then
            if Pool_Record then
               From := P + Counted_Header_Length;
               if From > Next or else Offset (A (P + Length_At)) > Next - From then
                  return;
               end if;
               To := From + Offset (A (P + Length_At));
            else
               if not Has_Value then
                  return;
               end if;
               if Found.Kind in Scalar_Width and then Found.Has_Flat then
                  From := Found.Flat_At;
                  To := From + Found.Flat_Length;
               else
                  From := P + Pair_Length;
                  To := From;
               end if;
               while From < To and then A (From) = 0 loop
                  pragma Loop_Invariant (From >= P + Pair_Length and then From <= To and then To <= Next);
                  pragma Loop_Variant (Increases => From);
                  From := From + 1;
               end loop;
            end if;
            declare
               Before_Pool : constant Tally := C with Ghost;
            begin
               Add_Pooled (A, From, To - From, Selector_Strings, C.Selector_Strings, Strings, C.Strings);
               pragma Assert (Items_Within (Items, Before_Pool.Items, Before_Pool.Strings));
               pragma
                 Assert
                   (for all R in 0 .. Offset'Min (C.Items, Items'Length) - 1 =>
                      Span_Within (Items (R).Text_At, Items (R).Text_Len, C.Strings));
            end;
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

      procedure Try_Captures (F : in out Object_State; Consumed : out Boolean) with
        Pre  => Placed and then Framed and then Depth > 0 and then Within (C, Before),
        Post =>
          Placed
          and then Within (C, After)
          and then (if not Consumed then C = C'Old)
          and then C.Objects = C.Objects'Old
          and then C.Text_Runs = C.Text_Runs'Old
          and then C.Selector_Ranges = C.Selector_Ranges'Old
          and then C.Selector_Strings >= C.Selector_Strings'Old
          and then Same_Class (F'Old, F)
      is
         Last     : Optional_Offset := None;
         Best     : Capture_Kind := Capture_Kind'First;
         Has_Best : Boolean;
      begin
         Consumed := False;
         for Rank in Capture_Kind loop
            pragma Loop_Invariant (not Consumed and then C = C'Loop_Entry);
            pragma Loop_Invariant (Placed);
            pragma Loop_Invariant (Same_Class (F'Loop_Entry, F));
            Has_Best := False;
            for K in Capture_Kind loop
               if Caps (K).Live
                 and then Caps (K).Owner = Depth - 1
                 and then Caps (K).Base > Last
                 and then (not Has_Best or else Caps (K).Base < Caps (Best).Base)
               then
                  Best := K;
                  Has_Best := True;
               end if;
            end loop;
            exit when not Has_Best;
            Capture_Record (Best, F, Consumed);
            exit when Consumed;
            Last := Caps (Best).Base;
         end loop;
      end Try_Captures;

      procedure Record_Opcode (F : in out Object_State) with
        Pre  => Placed and then Framed and then A (P) = Lead_Record and then Within (C, Before),
        Post =>
          Placed
          and then Within (C, After)
          and then C.Objects = C.Objects'Old
          and then C.Text_Runs = C.Text_Runs'Old
          and then C.Selector_Ranges = C.Selector_Ranges'Old
          and then C.Selector_Strings = C.Selector_Strings'Old
          and then Same_Class (F'Old, F)
      is
         Start    : constant Offset := P + Record_Header_Length (A, P);
         Length   : constant Offset := Next - Start;
         Opcode   : constant U8 := A (P + Id_At);
         At_Text  : constant Offset := C.Strings;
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
                        Offset            => U32 (Start - Lo),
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
                     F.Detail.Label_Offset := U32 (P - Lo);
                     F.Detail.Label_Length := U32 (Next - P);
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
               if F.Payload.Class = Foreign_Call_Payload
                 and then not Has (F.Payload.Call.Present, Bd_Foreign_Call_Field_Library_Path)
               then
                  Texts.Put_Path (A, Start, Length, Strings, C.Strings, Found, Put);
                  if Found then
                     F.Payload.Call.Library_Path_At := U32 (At_Text);
                     F.Payload.Call.Library_Path_Len := U32 (Put);
                     F.Payload.Call.Present := F.Payload.Call.Present or Bd_Foreign_Call_Field_Library_Path;
                  end if;
               end if;

            when Opcode_Symbol_Name =>
               F.Object.Type_Evidence := F.Object.Type_Evidence or Type_Evidence_Cln_Node;
               if F.Payload.Class = Foreign_Call_Payload
                 and then not Has (F.Payload.Call.Present, Bd_Foreign_Call_Field_Entry_Point)
               then
                  Texts.Put_Text (A, Start, Length, Strings, C.Strings, Found, Put);
                  if Found then
                     F.Payload.Call.Entry_Point_At := U32 (At_Text);
                     F.Payload.Call.Entry_Point_Len := U32 (Put);
                     F.Payload.Call.Present := F.Payload.Call.Present or Bd_Foreign_Call_Field_Entry_Point;
                  end if;
               end if;

            when Opcode_Plot_Name =>
               if F.Payload.Class = Graph_Payload then
                  Texts.Put_Text (A, Start, Length, Strings, C.Strings, Found, Put);
                  if Found then
                     Add (C.Plot_Names, Added);
                     if Added < Plot_Names'Length then
                        Plot_Names (Added) :=
                          (Owner => To_U32 (F.Object.Payload), Text_At => U32 (At_Text), Text_Len => U32 (Put));
                     end if;
                     F.Payload.Graph.Plot_Names_Count := F.Payload.Graph.Plot_Names_Count + 1;
                  end if;
               end if;

            when others =>
               null;
         end case;
      end Record_Opcode;

      procedure Reference (F : in out Object_State; Owner : Row_Index) with
        Pre  => Placed and then Framed and then Within (C, Before),
        Post =>
          Placed
          and then Within (C, After)
          and then C.Objects = C.Objects'Old
          and then C.Text_Runs = C.Text_Runs'Old
          and then C.Selector_Ranges = C.Selector_Ranges'Old
          and then C.Selector_Strings = C.Selector_Strings'Old
          and then Same_Class (F'Old, F)
      is
         Wide  : Boolean;
         Added : Offset;
      begin
         if Hi - P < Reference_Length
           or else A (P + Reference_Item_Count_At) /= Reference_Item_Count
           or else A (P + Reference_Tag_At) /= Type_Tag_Oid
         then
            return;
         end if;
         Wide := (A (P + Reference_Oid_At) and Wide_Bit) /= 0;
         if Wide and then Hi - P < Reference_Wide_Length then
            return;
         end if;
         Add (C.Refs, Added);
         if Added < Refs'Length then
            Refs (Added) :=
              (Owner  => U32 (Owner),
               Target =>
                 (if Wide then Be32 (A, P + Reference_Wide_Oid_At) else U32 (Be16 (A, P + Reference_Oid_At))),
               Kind   => Raw_Id (A (P), A (P + Id_At)));
         end if;
         F.Object.Refs_End := F.Object.Refs_End + 1;
      end Reference;

      procedure Apply (F : in out Object_State; Which : Attribute; R : Attr) with
        Pre  =>
          Placed
          and then Framed
          and then Within (C, Before)
          and then R.Found
          and then Inside (R, P, Hi)
          and then (if R.Has_Flat then R.Flat_At + R.Flat_Length <= Next),
        Post =>
          Placed
          and then Within (C, After)
          and then C.Objects = C.Objects'Old
          and then C.Text_Runs = C.Text_Runs'Old
          and then C.Selector_Ranges = C.Selector_Ranges'Old
          and then C.Selector_Strings = C.Selector_Strings'Old
          and then Same_Class (F'Old, F)
      is
         At_Text : constant Offset := C.Strings;
         Bit     : U8;
         Put     : Offset;
         Added   : Offset;
      begin
         case Which is
            when Attr_None =>
               null;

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

            when Color_Attribute =>
               if Has_Rgb (R) then
                  Bit :=
                    (case Color_Attribute'(Which) is
                       when Attr_Background_Color => Object_Color_Field_Bg_Rgb,
                       when Attr_Fg_Color => Object_Color_Field_Fg_Rgb,
                       when Attr_Content_Color => Object_Color_Field_Content_Rgb,
                       when Attr_Chrome_Color => Object_Color_Field_Chrome_Rgb);
                  if not Has (F.Color.Present, Bit) then
                     Ensure_Color (F, C.Colors);
                     F.Color.Present := F.Color.Present or Bit;
                     case Color_Attribute'(Which) is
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

            when Attr_Cosm_Color_B =>
               if R.Has_Int
                 and then F.Object.Class_Code = Class_Text_Label
                 and then not Has (F.Detail.Present, Object_Detail_Field_Label_Mode_Word)
               then
                  Ensure_Detail (F, C.Details);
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
                  Ensure_Detail (F, C.Details);
                  Texts.Put_Bytes (A, R.Flat_At, R.Flat_Length, Strings, C.Strings);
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
                  Ensure_Detail (F, C.Details);
                  Texts.Put_Bytes (A, R.Flat_At, R.Flat_Length, Strings, C.Strings);
                  F.Detail.Present := F.Detail.Present or Object_Detail_Field_Display_Format;
                  F.Detail.Display_Format_At := U32 (At_Text);
                  F.Detail.Display_Format_Len := U32 (R.Flat_Length);
               end if;

            when Attr_Term_Bounds =>
               if R.Kind = Width_Rect and then not Has (F.Object.Present, Object_Field_Term_Bounds) then
                  F.Object.Present := F.Object.Present or Object_Field_Term_Bounds;
                  F.Object.Term_Bounds_Top := R.Top;
                  F.Object.Term_Bounds_Left := R.Left;
                  F.Object.Term_Bounds_Bottom := R.Bottom;
                  F.Object.Term_Bounds_Right := R.Right;
               end if;

            when Attr_Term_Bmps =>
               if R.Has_Int and then not Has (F.Detail.Present, Object_Detail_Field_Term_Bmp) then
                  Ensure_Detail (F, C.Details);
                  F.Detail.Present := F.Detail.Present or Object_Detail_Field_Term_Bmp;
                  F.Detail.Term_Bmp := R.Int;
               end if;

            when Attr_Con_Num =>
               if R.Has_Int
                 and then F.Object.Class_Code = Fp_Class_Dco
                 and then not Has (F.Detail.Present, Object_Detail_Field_Con_Num)
               then
                  Ensure_Detail (F, C.Details);
                  F.Detail.Present := F.Detail.Present or Object_Detail_Field_Con_Num;
                  F.Detail.Con_Num := R.Int;
               end if;

            when Attr_Const_Value =>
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
                  F.Payload.Constant_Value.Raw_At := U32 (R.Flat_At - Lo);
                  F.Payload.Constant_Value.Raw_Len := U32 (R.Flat_Length);
                  F.Payload.Constant_Value.Present := F.Payload.Constant_Value.Present or Bd_Constant_Field_Raw;
               end if;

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
                  F.Payload.Signal.Wire_Table_At := U32 (R.Flat_At - Lo);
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

            when Attr_Plot_Color =>
               if Has_Rgb (R) and then F.Payload.Class = Graph_Payload then
                  Add (C.Plot_Colors, Added);
                  if Added < Plot_Colors'Length then
                     Plot_Colors (Added) := (Owner => To_U32 (F.Object.Payload), Rgb => Rgb (R));
                  end if;
                  F.Payload.Graph.Plot_Colors_Count := F.Payload.Graph.Plot_Colors_Count + 1;
               end if;
         end case;
      end Apply;

      procedure Plain_Record (F : in out Object_State; Owner : Row_Index) with
        Pre  => Placed and then Framed and then Depth > 0 and then Within (C, Before),
        Post =>
          Placed
          and then Within (C, After)
          and then C.Objects = C.Objects'Old
          and then C.Text_Runs = C.Text_Runs'Old
          and then C.Selector_Ranges = C.Selector_Ranges'Old
          and then C.Selector_Strings >= C.Selector_Strings'Old
          and then Same_Class (F'Old, F)
      is
         Consumed : Boolean := False;
         Which    : Attribute;
         Found    : Attr;
      begin
         if Caps (Font_Runs).Live or else Caps (Array_Index).Live or else Caps (Selector).Live then
            Try_Captures (F, Consumed);
         end if;
         if Consumed then
            return;
         end if;
         if A (P) = Lead_Record then
            Record_Opcode (F);
         elsif (A (P) and Lead_Ref_Mask) = Lead_Ref then
            Reference (F, Owner);
         else
            Which := Attribute_Of (Bd, Raw_Id (A (P), A (P + Id_At)));
            if Which /= Attr_None then
               Found := Decode (A, P, Hi);
               if Found.Found then
                  Apply (F, Which, Found);
               end if;
            end if;
         end if;
      end Plain_Record;

      procedure Top_Record with
        Pre  =>
          Placed and then Framed and then Within (C, Before) and then Ordered and then Captures_Valid and then Depth > 0,
        Post =>
          Placed
          and then Within (C, After)
          and then Ordered
          and then Captures_Valid
          and then C.Objects = C.Objects'Old
          and then Depth = Depth'Old
      is
      begin
         Plain_Record (Stack (Depth - 1).State, Stack (Depth - 1).Row);
         pragma Assert (Stack (Depth - 1)'Initialized);
         pragma Assert (for all J in 0 .. Depth - 1 => Stack (J)'Initialized);
      end Top_Record;

   begin
      while Next < Hi loop
         pragma Loop_Invariant (Next >= Lo + First_Record);
         pragma Loop_Invariant (Within (C, Walked + (Next - Lo - First_Record)));
         pragma Loop_Invariant (Ordered and then Captures_Valid);
         pragma Loop_Invariant (Placed);
         pragma Loop_Invariant (Groups <= Next - Lo);
         pragma Loop_Invariant (Counted (Next));
         pragma Loop_Invariant (if Roomy then Stack_Overflow = Stack_Overflow'Loop_Entry);
         pragma Loop_Variant (Increases => Next);
         P := Next;
         Step := Record_Length (A, P, Hi);
         exit when Step = 0 or else Step > Hi - P;
         Next := P + Step;
         Lead := A (P);
         Header := (if Lead in Lead_Open_First .. Lead_Header_Last then Header_Length (A, P, Hi) else 0);
         if Header /= 0 then
            Open_Object;
            if Stack_Overflow then
               return;
            end if;
         elsif Lead in Lead_Open_First .. Lead_Open_Last
           and then Hi - P >= List_Items_At
           and then Is_Type_Tag (A (P + List_Tag_At))
         then
            Open_Group;
         elsif Lead in Lead_Close_First .. Lead_Close_Last then
            Close_Scope;
         elsif Depth > 0 then
            Top_Record;
         end if;
      end loop;
      pragma Assert (Placed);

      if Caps (Font_Runs).Live then
         C.Text_Runs := Caps (Font_Runs).First;
      end if;
      if Caps (Selector).Live then
         if Caps (Selector).In_Pool then
            C.Selector_Strings := Caps (Selector).First;
         else
            C.Selector_Ranges := Caps (Selector).First;
         end if;
      end if;
      for J in 0 .. Depth - 1 loop
         pragma Loop_Invariant (for all K in 0 .. Depth - 1 => Stack (K)'Initialized);
         pragma Loop_Invariant (Placed);
         if Stack (J).State.Object.End_Field = 0 then
            Stack (J).State.Object.End_Field := U32 (Hi - Lo);
         end if;
         Store_Object (Stack (J), Objects, Colors, Details);
         Store_Payload (Stack (J).State, Constants, Frame_Rows, Signals, Primitives, Calls, Numerics, Graphs);
      end loop;
   end Walk_Heap;

   procedure Measure (Rows : Container.Section_Table; Budget : Total; Heap_Bytes : out Total; Sections : out Offset)
   is
   begin
      Heap_Bytes := 0;
      Sections := 0;
      for Row in Rows'Range loop
         pragma Loop_Invariant (Heap_Bytes <= Budget and then Sections <= Row);
         if Rows (Row).Tag in Bd_Tag | Fp_Tag and then Rows (Row).Body_Len >= Min_Body_Length then
            Heap_Bytes := Heap_Bytes + Offset'Min (Offset (Rows (Row).Body_Len), Budget - Heap_Bytes);
            Sections := Sections + 1;
         end if;
      end loop;
   end Measure;

   function Heaps_So_Far (Heaps : Heap_Table; Count : Offset; Objects : Offset; Sections : Offset) return Boolean is
     (if Count <= Heaps'Length
      then
        (for all R in 0 .. Count - 1 =>
           Offset (Heaps (R).Section) < Sections
           and then Heaps (R).Kind <= Heap_Kind'Pos (Heap_Kind'Last)
           and then Heap_First (Heaps, R) = (if R = 0 then 0 else Heap_End (Heaps, R - 1)))
        and then (if Count = 0 then Objects = 0 else Heap_End (Heaps, Count - 1) = Objects));

   procedure Add_Heap
     (Heaps    : in out Heap_Table;
      Count    : in out Offset;
      Section  : Offset;
      Kind     : Heap_Kind;
      First    : Offset;
      Objects  : Offset;
      Sections : Offset)
   with
     Pre  =>
       Count <= Max_Walked
       and then Section < Sections
       and then Sections <= Max_Rows
       and then First <= Objects
       and then Objects <= Max_Walked
       and then Heaps_So_Far (Heaps, Count, First, Sections),
     Post => Count = Count'Old + 1 and then Heaps_So_Far (Heaps, Count, Objects, Sections)
   is
      Before : constant Heap_Table := Heaps with Ghost;
   begin
      if Count < Heaps'Length then
         Heaps (Count) :=
           (Section       => U32 (Section),
            Objects_First => U32 (First),
            Objects_Count => U32 (Objects - First),
            Kind          => Heap_Kind'Pos (Kind));
         pragma Assert (for all R in 0 .. Count - 1 => Heaps (R) = Before (R));
         pragma Assert (Heap_First (Heaps, Count) = First);
         pragma Assert (Heap_End (Heaps, Count) = Objects);
         pragma Assert (if Count > 0 then Heap_End (Heaps, Count - 1) = First);
         pragma Assert
           (for all R in 0 .. Count - 1 =>
              Heap_First (Heaps, R) = (if R = 0 then 0 else Heap_End (Heaps, R - 1)));
      end if;
      Count := Count + 1;
   end Add_Heap;

   procedure Heaps_Are_Tiled (Heaps : Heap_Table; Count : Offset; Objects : Offset; Sections : Offset) with
     Ghost,
     Pre  => Count <= Heaps'Length and then Heaps_So_Far (Heaps, Count, Objects, Sections),
     Post => Heaps_Tiled (Heaps (0 .. Count - 1), Objects, Sections)
   is
      Part : constant Heap_Table := Heaps (0 .. Count - 1);
   begin
      pragma Assert (for all R in 0 .. Count - 1 => Part (R) = Heaps (R));
      pragma Assert (for all R in 0 .. Count - 1 => Heap_First (Part, R) = Heap_First (Heaps, R));
      pragma Assert (for all R in 0 .. Count - 1 => Heap_End (Part, R) = Heap_End (Heaps, R));
      pragma Assert
        (for all R in Part'Range => Heap_First (Part, R) = (if R = 0 then 0 else Heap_End (Part, R - 1)));
      pragma Assert (Heaps_Tiled (Part, Objects, Sections));
   end Heaps_Are_Tiled;

   function Longest_Heap (Rows : Container.Section_Table) return Offset with
     Post =>
       Longest_Heap'Result <= U32_Last
       and then
         (for all Row in Rows'Range =>
            (if Rows (Row).Tag in Bd_Tag | Fp_Tag then Offset (Rows (Row).Body_Len) <= Longest_Heap'Result))
   is
      Longest : Offset := 0;
   begin
      for Row in Rows'Range loop
         pragma Loop_Invariant (Longest <= U32_Last);
         pragma Loop_Invariant
           (for all R in 0 .. Row - 1 =>
              (if Rows (R).Tag in Bd_Tag | Fp_Tag then Offset (Rows (R).Body_Len) <= Longest));
         if Rows (Row).Tag in Bd_Tag | Fp_Tag then
            Longest := Offset'Max (Longest, Offset (Rows (Row).Body_Len));
         end if;
      end loop;
      return Longest;
   end Longest_Heap;

   function Stack_Bound (Rows : Container.Section_Table) return Offset is
     (Longest_Heap (Rows) / Min_Object_Bytes + 1);

   procedure Walk_Section
     (File             : Bytes;
      Inflated         : Bytes;
      Inflated_Length  : Offset;
      Row              : Section_Row;
      Kind             : Heap_Kind;
      Walked           : Offset;
      Stack            : in out Frame_Array;
      Objects          : in out Object_Table;
      Bounds           : in out Bounds_Table;
      Colors           : in out Color_Table;
      Details          : in out Detail_Table;
      Refs             : in out Ref_Table;
      Text_Runs        : in out Text_Run_Table;
      Items            : in out Item_Table;
      Selector_Ranges  : in out Selector_Range_Table;
      Selector_Strings : in out Selector_String_Table;
      Plot_Names       : in out Plot_Name_Table;
      Plot_Colors      : in out Plot_Color_Table;
      Constants        : in out Constant_Table;
      Frame_Rows       : in out Frames_Table;
      Signals          : in out Signal_Table;
      Primitives       : in out Primitive_Table;
      Calls            : in out Foreign_Call_Table;
      Numerics         : in out Numeric_Range_Table;
      Graphs           : in out Graph_Table;
      Strings          : in out Bytes;
      C                : in out Tally;
      Stack_Overflow   : in out Boolean;
      Found            : out Boolean)
   with
     Relaxed_Initialization => Stack,
     Pre  =>
       Stack'First = 0
       and then Inflated_Length <= Inflated'Length
       and then Offset (Row.Body_Len) >= Min_Body_Length
       and then Walked <= Max_Walked
       and then Offset (Row.Body_Len) <= Max_Walked - Walked
       and then Within (C, Walked)
       and then Texts_Placed (Items, Selector_Strings, C),
     Post =>
       Within (C, Walked + Offset (Row.Body_Len))
       and then C.Objects >= C.Objects'Old
       and then Texts_Placed (Items, Selector_Strings, C)
       and then (if Stack'Length > Offset (Row.Body_Len) / Min_Object_Bytes then Stack_Overflow = Stack_Overflow'Old)
       and then (if not Found then C = C'Old and then Stack_Overflow = Stack_Overflow'Old)
   is
      Lo     : constant Offset := Offset (Row.Body_At);
      Length : constant Offset := Offset (Row.Body_Len);
   begin
      Found := False;
      if Row.Compressed /= 0 then
         if Lo <= Inflated_Length and then Length <= Inflated_Length - Lo then
            Found := True;
            Walk_Heap
              (Inflated,
               Lo,
               Lo + Length,
               Kind,
               Walked,
               Stack,
               Objects,
               Bounds,
               Colors,
               Details,
               Refs,
               Text_Runs,
               Items,
               Selector_Ranges,
               Selector_Strings,
               Plot_Names,
               Plot_Colors,
               Constants,
               Frame_Rows,
               Signals,
               Primitives,
               Calls,
               Numerics,
               Graphs,
               Strings,
               C,
               Stack_Overflow);
         end if;
      elsif Lo <= File'Length and then Length <= File'Length - Lo then
         Found := True;
         Walk_Heap
           (File,
            Lo,
            Lo + Length,
            Kind,
            Walked,
            Stack,
            Objects,
            Bounds,
            Colors,
            Details,
            Refs,
            Text_Runs,
            Items,
            Selector_Ranges,
            Selector_Strings,
            Plot_Names,
            Plot_Colors,
            Constants,
            Frame_Rows,
            Signals,
            Primitives,
            Calls,
            Numerics,
            Graphs,
            Strings,
            C,
            Stack_Overflow);
      end if;
   end Walk_Section;

   procedure Walk
     (File             : Bytes;
      Rows             : Container.Section_Table;
      Inflated         : Bytes;
      Inflated_Length  : Offset;
      Stack            : in out Frame_Array;
      Heaps            : in out Heap_Table;
      Objects          : in out Object_Table;
      Bounds           : in out Bounds_Table;
      Colors           : in out Color_Table;
      Details          : in out Detail_Table;
      Refs             : in out Ref_Table;
      Text_Runs        : in out Text_Run_Table;
      Items            : in out Item_Table;
      Selector_Ranges  : in out Selector_Range_Table;
      Selector_Strings : in out Selector_String_Table;
      Plot_Names       : in out Plot_Name_Table;
      Plot_Colors      : in out Plot_Color_Table;
      Constants        : in out Constant_Table;
      Frame_Rows       : in out Frames_Table;
      Signals          : in out Signal_Table;
      Primitives       : in out Primitive_Table;
      Calls            : in out Foreign_Call_Table;
      Numerics         : in out Numeric_Range_Table;
      Graphs           : in out Graph_Table;
      Strings          : in out Bytes;
      C                : out Tally;
      Stack_Overflow   : out Boolean)
   is
      Total  : constant Offset := Walk_Budget (File'Length, Inflated_Length);
      Own    : constant Offset := Container.Own_Rows (Rows);
      Budget : Offset := Total;
      Walked : Offset := 0;
      Count  : Offset := 0;
      Length : Offset;
      First  : Offset;
      Found  : Boolean;
   begin
      C := No_Rows;
      Stack_Overflow := False;
      for Kind in Heap_Kind loop
         pragma Loop_Invariant (Within (C, Walked) and then Walked + Budget = Total and then not Stack_Overflow);
         pragma Loop_Invariant (Min_Record_Bytes * Count <= Walked);
         pragma Loop_Invariant (Heaps_So_Far (Heaps, Count, C.Objects, Rows'Length));
         pragma Loop_Invariant (Texts_Placed (Items, Selector_Strings, C));
         for Row in 0 .. Own - 1 loop
            pragma Loop_Invariant (Within (C, Walked) and then Walked + Budget = Total and then not Stack_Overflow);
            pragma Loop_Invariant (Min_Record_Bytes * Count <= Walked);
            pragma Loop_Invariant (Heaps_So_Far (Heaps, Count, C.Objects, Rows'Length));
            pragma Loop_Invariant (Texts_Placed (Items, Selector_Strings, C));
            Length := Offset (Rows (Row).Body_Len);
            if Rows (Row).Tag = Tag_Word (Kind) and then Length >= Min_Body_Length and then Length <= Budget then
               pragma Assert (Length <= Longest_Heap (Rows));
               pragma Assert (if Stack'Length >= Stack_Bound (Rows) then Stack'Length > Length / Min_Object_Bytes);
               Budget := Budget - Length;
               First := C.Objects;
               Walk_Section
                 (File,
                  Inflated,
                  Inflated_Length,
                  Rows (Row),
                  Kind,
                  Walked,
                  Stack,
                  Objects,
                  Bounds,
                  Colors,
                  Details,
                  Refs,
                  Text_Runs,
                  Items,
                  Selector_Ranges,
                  Selector_Strings,
                  Plot_Names,
                  Plot_Colors,
                  Constants,
                  Frame_Rows,
                  Signals,
                  Primitives,
                  Calls,
                  Numerics,
                  Graphs,
                  Strings,
                  C,
                  Stack_Overflow,
                  Found);
               Walked := Walked + Length;
               if Stack_Overflow then
                  C.Heaps := Count;
                  return;
               end if;
               if Found then
                  Add_Heap (Heaps, Count, Row, Kind, First, C.Objects, Rows'Length);
               end if;
            end if;
         end loop;
      end loop;
      C.Heaps := Count;
      if Count <= Heaps'Length then
         Heaps_Are_Tiled (Heaps, Count, C.Objects, Rows'Length);
      end if;
   end Walk;

   procedure Group_Refs (Objects : in out Object_Table; Source : Ref_Table; Target : in out Ref_Table) is
      Next  : U32 := 0;
      Size  : U32;
      Owner : Offset;
      Slot  : Offset;
   begin
      for Row in Objects'Range loop
         Size := Objects (Row).Refs_End;
         Objects (Row).Refs_End := Next;
         Next := Next + Size;
      end loop;
      for Row in Source'Range loop
         Owner := Offset (Source (Row).Owner);
         if Owner < Objects'Length then
            Slot := Offset (Objects (Owner).Refs_End);
            if Slot < Target'Length then
               Target (Slot) := Source (Row);
            end if;
            Objects (Owner).Refs_End := Objects (Owner).Refs_End + 1;
         end if;
      end loop;
   end Group_Refs;

   procedure Group_Plot_Names (Graphs : in out Graph_Table; Source : Plot_Name_Table; Target : in out Plot_Name_Table)
   is
      Next  : U32 := 0;
      Owner : Offset;
      Slot  : Offset;
   begin
      for Row in Graphs'Range loop
         Graphs (Row).Plot_Names_First := Next;
         Next := Next + Graphs (Row).Plot_Names_Count;
      end loop;
      for Row in Source'Range loop
         Owner := Offset (Source (Row).Owner);
         if Owner < Graphs'Length then
            Slot := Offset (Graphs (Owner).Plot_Names_First);
            if Slot < Target'Length then
               Target (Slot) := Source (Row);
            end if;
            Graphs (Owner).Plot_Names_First := Graphs (Owner).Plot_Names_First + 1;
         end if;
      end loop;
      for Row in Graphs'Range loop
         Graphs (Row).Plot_Names_First := Graphs (Row).Plot_Names_First - Graphs (Row).Plot_Names_Count;
      end loop;
   end Group_Plot_Names;

   procedure Group_Plot_Colors
     (Graphs : in out Graph_Table; Source : Plot_Color_Table; Target : in out Plot_Color_Table)
   is
      Next  : U32 := 0;
      Owner : Offset;
      Slot  : Offset;
   begin
      for Row in Graphs'Range loop
         Graphs (Row).Plot_Colors_First := Next;
         Next := Next + Graphs (Row).Plot_Colors_Count;
      end loop;
      for Row in Source'Range loop
         Owner := Offset (Source (Row).Owner);
         if Owner < Graphs'Length then
            Slot := Offset (Graphs (Owner).Plot_Colors_First);
            if Slot < Target'Length then
               Target (Slot) := Source (Row);
            end if;
            Graphs (Owner).Plot_Colors_First := Graphs (Owner).Plot_Colors_First + 1;
         end if;
      end loop;
      for Row in Graphs'Range loop
         Graphs (Row).Plot_Colors_First := Graphs (Row).Plot_Colors_First - Graphs (Row).Plot_Colors_Count;
      end loop;
   end Group_Plot_Colors;

end Lw.Heap;
