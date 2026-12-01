with Lw.Octets;

package body Lw.Heap_Section is

   use Lw.Octets;
   use Lw.Records;
   use Lw.Tables;
   use all type Lw.Heap_Rows.Payload_Class;

   Entry_Depth : constant := 2;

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

   function Initial_Payload (Class : Heap_Rows.Payload_Class) return Payload_State is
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

   procedure Reserve_Payload
     (Class     : Heap_Rows.Payload_Class;
      Used      : Offset;
      Constants : in out Constant_Table;
      Constant_Rows  : Offset;
      Calls     : in out Foreign_Call_Table;
      Call_Rows      : Offset)
   with
     Pre  =>
       Constant_Rows < Max_Rows
       and then Call_Rows < Max_Rows
       and then Constants_Within (Constants, Constant_Rows, Used)
       and then Calls_Within (Calls, Call_Rows, Used),
     Post =>
       Constants_Within (Constants, Constant_Rows + (if Class = Constant_Payload then 1 else 0), Used)
       and then Calls_Within (Calls, Call_Rows + (if Class = Foreign_Call_Payload then 1 else 0), Used)
   is
   begin
      if Class = Constant_Payload and then Constant_Rows < Constants'Length then
         Constants (Constant_Rows).Text_At := 0;
         Constants (Constant_Rows).Text_Len := 0;
      elsif Class = Foreign_Call_Payload and then Call_Rows < Calls'Length then
         Calls (Call_Rows).Library_Path_At := 0;
         Calls (Call_Rows).Library_Path_Len := 0;
         Calls (Call_Rows).Entry_Point_At := 0;
         Calls (Call_Rows).Entry_Point_Len := 0;
      end if;
   end Reserve_Payload;

   procedure Store_Payload
     (S          : Object_State;
      Used       : Offset;
      Constant_Rows   : Offset;
      Call_Rows       : Offset;
      Constants  : in out Constant_Table;
      Frame_Rows : in out Frames_Table;
      Signals    : in out Signal_Table;
      Primitives : in out Primitive_Table;
      Calls      : in out Foreign_Call_Table;
      Numerics   : in out Numeric_Range_Table;
      Graphs     : in out Graph_Table)
   with
     Pre  =>
       Texts_Placed (S, Used)
       and then Constants_Within (Constants, Constant_Rows, Used)
       and then Calls_Within (Calls, Call_Rows, Used),
     Post => Constants_Within (Constants, Constant_Rows, Used) and then Calls_Within (Calls, Call_Rows, Used)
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
     (F         : Frame;
      End_Field : U32;
      Count     : Offset;
      L         : Link_Counts;
      Objects   : in out Object_Table;
      Colors    : in out Color_Table;
      Details   : in out Detail_Table)
   with
     Pre  => Linked (F.State, L) and then Objects_Within (Objects, Count, L),
     Post => Objects_Within (Objects, Count, L)
   is
   begin
      if F.Row < Objects'Length then
         Objects (F.Row) := (F.State.Object with delta Parent => F.Parent, End_Field => End_Field);
      end if;
      if F.State.Object.Color >= 0 and then Offset (F.State.Object.Color) < Colors'Length then
         Colors (Offset (F.State.Object.Color)) := F.State.Color;
      end if;
      if F.State.Object.Detail >= 0 and then Offset (F.State.Object.Detail) < Details'Length then
         Details (Offset (F.State.Object.Detail)) := F.State.Detail;
      end if;
   end Store_Object;

   procedure Reserve_Object (Objects : in out Object_Table; Row : Offset; L : Link_Counts) with
     Pre  => Row < Max_Rows and then Objects_Within (Objects, Row, L),
     Post => Objects_Within (Objects, Row + 1, L)
   is
   begin
      if Row < Objects'Length then
         Objects (Row).Parent := None;
         Objects (Row).Bounds := None;
         Objects (Row).Color := None;
         Objects (Row).Detail := None;
      end if;
   end Reserve_Object;

   procedure Try_Captures
     (A                : Bytes;
      K                : Cursor;
      Caps             : Capture_Set;
      Top              : Offset;
      F                : in out Object_State;
      Text_Runs        : in out Text_Run_Table;
      Selector_Ranges  : in out Selector_Range_Table;
      Selector_Strings : in out Selector_String_Table;
      Strings          : in out Bytes;
      C                : in out Tally;
      Consumed         : out Boolean)
   with
     Pre  =>
       Framed (A, K)
       and then Within (C, Before (K))
       and then Linked (F, Links (C))
       and then Texts_Placed (F, C.Strings)
       and then Pool_Within (Selector_Strings, C.Selector_Strings, C.Strings),
     Post =>
       Within (C, After (K))
       and then (if not Consumed then C = C'Old)
       and then
         C
         = (C'Old
            with delta Details => C.Details, Selector_Strings => C.Selector_Strings, Strings => C.Strings)
       and then C.Details >= C'Old.Details
       and then C.Selector_Strings >= C'Old.Selector_Strings
       and then C.Strings >= C'Old.Strings
       and then Same_Class (F'Old, F)
       and then Linked (F, Links (C))
       and then Texts_Placed (F, C.Strings)
       and then Pool_Within (Selector_Strings, C.Selector_Strings, C.Strings)
   is
      Last     : Optional_Offset := None;
      Best     : Capture_Kind := Capture_Kind'First;
      Has_Best : Boolean;
   begin
      Consumed := False;
      for Rank in Capture_Kind loop
         pragma Loop_Invariant (not Consumed and then C = C'Loop_Entry);
         pragma Loop_Invariant (Pool_Within (Selector_Strings, C.Selector_Strings, C.Strings));
         pragma Loop_Invariant (Same_Class (F'Loop_Entry, F) and then Linked (F, Links (C)));
         pragma Loop_Invariant (Texts_Placed (F, C.Strings));
         Has_Best := False;
         for Kind in Capture_Kind loop
            if Caps (Kind).Live
              and then Caps (Kind).Owner = Top
              and then Caps (Kind).Base > Last
              and then (not Has_Best or else Caps (Kind).Base < Caps (Best).Base)
            then
               Best := Kind;
               Has_Best := True;
            end if;
         end loop;
         exit when not Has_Best;
         Capture_Record
           (A, K, Best, Caps (Best), F, Text_Runs, Selector_Ranges, Selector_Strings, Strings, C, Consumed);
         exit when Consumed;
         Last := Caps (Best).Base;
      end loop;
   end Try_Captures;

   procedure Plain_Record
     (A                : Bytes;
      K                : Cursor;
      Caps             : Capture_Set;
      Top              : Offset;
      Owner            : Row_Index;
      F                : in out Object_State;
      Bounds           : in out Bounds_Table;
      Refs             : in out Ref_Table;
      Text_Runs        : in out Text_Run_Table;
      Items            : in out Item_Table;
      Selector_Ranges  : in out Selector_Range_Table;
      Selector_Strings : in out Selector_String_Table;
      Plot_Names       : in out Plot_Name_Table;
      Plot_Colors      : in out Plot_Color_Table;
      Strings          : in out Bytes;
      C                : in out Tally)
   with
     Pre  =>
       Framed (A, K)
       and then Within (C, Before (K))
       and then Owner < C.Objects
       and then Linked (F, Links (C))
       and then Texts_Placed (F, C.Strings)
       and then Placed (Refs, Items, Selector_Strings, Plot_Names, Plot_Colors, C),
     Post =>
       Within (C, After (K))
       and then Advanced (C'Old, C)
       and then Same_Class (F'Old, F)
       and then Linked (F, Links (C))
       and then Texts_Placed (F, C.Strings)
       and then Placed (Refs, Items, Selector_Strings, Plot_Names, Plot_Colors, C)
   is
      Consumed : Boolean := False;
      Used     : constant Offset := C.Strings with Ghost;
   begin
      if Caps (Font_Runs).Live or else Caps (Array_Index).Live or else Caps (Selector).Live then
         Try_Captures (A, K, Caps, Top, F, Text_Runs, Selector_Ranges, Selector_Strings, Strings, C, Consumed);
         Items_Grow (Items, C.Items, Used, C.Strings);
         Names_Grow (Plot_Names, C.Plot_Names, C.Graphs, Used, C.Strings);
      end if;
      if Consumed then
         return;
      end if;
      if A (K.P) = Lead_Record then
         Record_Opcode (A, K, F, Bounds, Items, Plot_Names, Strings, C);
         Pool_Grow (Selector_Strings, C.Selector_Strings, Used, C.Strings);
      elsif (A (K.P) and Lead_Ref_Mask) = Lead_Ref then
         Reference (A, K, Owner, Refs, C);
      else
         Attribute_Record (A, K, F, Plot_Colors, Strings, C);
         Items_Grow (Items, C.Items, Used, C.Strings);
         Pool_Grow (Selector_Strings, C.Selector_Strings, Used, C.Strings);
         Names_Grow (Plot_Names, C.Plot_Names, C.Graphs, Used, C.Strings);
      end if;
   end Plain_Record;

   function Keyed (Stack : Frame_Array; Depth : Offset) return Boolean with
     Ghost,
     Relaxed_Initialization => Stack,
     Post =>
       Keyed'Result
       = (Stack'First = 0
          and then Depth <= Stack'Length
          and then (for all J in 0 .. Depth - 1 => Stack (J)'Initialized)
          and then (for all J in 1 .. Depth - 1 => Stack (J - 1).Base_Groups <= Stack (J).Base_Groups)
          and then (for all J in 1 .. Depth - 1 => Stack (J - 1).Row < Stack (J).Row));

   function Keyed (Stack : Frame_Array; Depth : Offset) return Boolean is
     (Stack'First = 0
      and then Depth <= Stack'Length
      and then (for all J in 0 .. Depth - 1 => Stack (J)'Initialized)
      and then (for all J in 1 .. Depth - 1 => Stack (J - 1).Base_Groups <= Stack (J).Base_Groups)
      and then (for all J in 1 .. Depth - 1 => Stack (J - 1).Row < Stack (J).Row));

   procedure Keys_Kept (Earlier : Frame_Array; Later : Frame_Array; Depth : Offset) with
     Ghost,
     Relaxed_Initialization => (Earlier, Later),
     Pre  =>
       Keyed (Earlier, Depth)
       and then Later'First = 0
       and then Later'Length = Earlier'Length
       and then (for all J in 0 .. Depth - 1 => Later (J)'Initialized)
       and then
         (for all J in 0 .. Depth - 1 =>
            Later (J).Base_Groups = Earlier (J).Base_Groups and then Later (J).Row = Earlier (J).Row),
     Post => Keyed (Later, Depth)
   is
   begin
      null;
   end Keys_Kept;

   procedure Keys_Pushed (Earlier : Frame_Array; Later : Frame_Array; Depth : Offset) with
     Ghost,
     Relaxed_Initialization => (Earlier, Later),
     Pre  =>
       Keyed (Earlier, Depth)
       and then Later'First = 0
       and then Later'Length = Earlier'Length
       and then Depth < Later'Length
       and then (for all J in 0 .. Depth => Later (J)'Initialized)
       and then
         (for all J in 0 .. Depth - 1 =>
            Later (J).Base_Groups = Earlier (J).Base_Groups and then Later (J).Row = Earlier (J).Row)
       and then
         (if Depth > 0
          then
            Later (Depth - 1).Base_Groups <= Later (Depth).Base_Groups
            and then Later (Depth - 1).Row < Later (Depth).Row),
     Post => Keyed (Later, Depth + 1)
   is
   begin
      null;
   end Keys_Pushed;

   function Frame_Sound (S : Object_State; L : Link_Counts; Used : Offset; Bd : Boolean) return Boolean with
     Post =>
       Frame_Sound'Result
       = (S.Payload.Class = Heap_Rows.Payload_Of (Bd, S.Object.Class_Code)
          and then Linked (S, L)
          and then Texts_Placed (S, Used));

   function Frame_Sound (S : Object_State; L : Link_Counts; Used : Offset; Bd : Boolean) return Boolean is
     (S.Payload.Class = Heap_Rows.Payload_Of (Bd, S.Object.Class_Code)
      and then Linked (S, L)
      and then Texts_Placed (S, Used));

   function Ordered
     (Stack   : Frame_Array;
      Depth   : Offset;
      Groups  : Offset;
      Objects : Offset;
      L       : Link_Counts;
      Used    : Offset;
      Caps    : Capture_Set;
      Bd      : Boolean) return Boolean
   with
     Ghost,
     Relaxed_Initialization => Stack,
     Post =>
       Ordered'Result
       = (Keyed (Stack, Depth)
          and then
            (if Depth > 0 then Stack (Depth - 1).Base_Groups <= Groups and then Stack (Depth - 1).Row < Objects)
          and then (for all J in 0 .. Depth - 1 => Frame_Sound (Stack (J).State, L, Used, Bd))
          and then
            (if Caps (Selector).Live and then Caps (Selector).Owner < Depth
             then Stack (Caps (Selector).Owner).State.Object.Class_Code = Bd_Class_Case_Structure and then Bd));

   function Ordered
     (Stack   : Frame_Array;
      Depth   : Offset;
      Groups  : Offset;
      Objects : Offset;
      L       : Link_Counts;
      Used    : Offset;
      Caps    : Capture_Set;
      Bd      : Boolean) return Boolean
   is (Keyed (Stack, Depth)
       and then (if Depth > 0 then Stack (Depth - 1).Base_Groups <= Groups and then Stack (Depth - 1).Row < Objects)
       and then (for all J in 0 .. Depth - 1 => Frame_Sound (Stack (J).State, L, Used, Bd))
       and then
         (if Caps (Selector).Live and then Caps (Selector).Owner < Depth
          then Stack (Caps (Selector).Owner).State.Object.Class_Code = Bd_Class_Case_Structure and then Bd));

   function Held
     (Stack : Frame_Array; Depth : Offset; Groups : Offset; Caps : Capture_Set; Kind : Capture_Kind) return Boolean
   is (if Caps (Kind).Live
       then
         Stack'First = 0
         and then Caps (Kind).Owner < Depth
         and then Depth <= Stack'Length
         and then Stack (Caps (Kind).Owner)'Initialized
         and then Stack (Caps (Kind).Owner).Base_Groups <= Caps (Kind).Base
         and then Caps (Kind).Base <= Groups)
   with Ghost, Relaxed_Initialization => Stack;

   function Owned
     (Stack : Frame_Array; Depth : Offset; Groups : Offset; Caps : Capture_Set; Kind : Capture_Kind) return Boolean
   is (Held (Stack, Depth, Groups, Caps, Kind) and then (if Caps (Kind).Live then Caps (Kind).Base < Groups))
   with Ghost, Relaxed_Initialization => Stack;

   function Firsts_Valid (C : Tally; Caps : Capture_Set) return Boolean is
     ((if Caps (Font_Runs).Live then Caps (Font_Runs).First <= C.Text_Runs)
      and then
        (if Caps (Selector).Live
         then
           Caps (Selector).First <= (if Caps (Selector).In_Pool then C.Selector_Strings else C.Selector_Ranges)));

   function Captures_Valid
     (Stack : Frame_Array; Depth : Offset; Groups : Offset; C : Tally; Caps : Capture_Set) return Boolean
   is (Owned (Stack, Depth, Groups, Caps, Font_Runs)
       and then Owned (Stack, Depth, Groups, Caps, Array_Index)
       and then Owned (Stack, Depth, Groups, Caps, Selector)
       and then Firsts_Valid (C, Caps))
   with Ghost, Relaxed_Initialization => Stack;

   procedure Resound
     (Stack   : Frame_Array;
      Depth   : Offset;
      Fewer   : Link_Counts;
      More    : Link_Counts;
      Smaller : Offset;
      Larger  : Offset;
      Bd      : Boolean;
      Skip    : Offset)
   with
     Ghost,
     Relaxed_Initialization => Stack,
     Pre  =>
       Stack'First = 0
       and then Depth <= Stack'Length
       and then (for all J in 0 .. Depth - 1 => Stack (J)'Initialized)
       and then Covers (Fewer, More)
       and then Smaller <= Larger
       and then
         (for all J in 0 .. Depth - 1 =>
            (if J = Skip
             then Frame_Sound (Stack (J).State, More, Larger, Bd)
             else Frame_Sound (Stack (J).State, Fewer, Smaller, Bd))),
     Post => (for all J in 0 .. Depth - 1 => Frame_Sound (Stack (J).State, More, Larger, Bd))
   is
   begin
      for J in 0 .. Depth - 1 loop
         if J /= Skip then
            Linked_Grows (Stack (J).State, Fewer, More);
            Texts_Grow (Stack (J).State, Smaller, Larger);
         end if;
         pragma Loop_Invariant (for all K in 0 .. J => Frame_Sound (Stack (K).State, More, Larger, Bd));
      end loop;
   end Resound;

   procedure Ordered_Parts
     (Stack   : Frame_Array;
      Depth   : Offset;
      Groups  : Offset;
      Objects : Offset;
      L       : Link_Counts;
      Used    : Offset;
      Caps    : Capture_Set;
      Bd      : Boolean)
   with
     Ghost,
     Relaxed_Initialization => Stack,
     Pre  => Ordered (Stack, Depth, Groups, Objects, L, Used, Caps, Bd),
     Post =>
       Stack'First = 0
       and then Depth <= Stack'Length
       and then (for all J in 0 .. Depth - 1 => Stack (J)'Initialized)
       and then (for all J in 0 .. Depth - 1 => Frame_Sound (Stack (J).State, L, Used, Bd))
       and then (for all J in 0 .. Depth - 1 => Linked (Stack (J).State, L))
       and then (for all J in 0 .. Depth - 1 => Texts_Placed (Stack (J).State, Used))
       and then (if Depth > 0 then Stack (Depth - 1).Row < Objects and then Stack (Depth - 1).Base_Groups <= Groups)
       and then
         (if Caps (Selector).Live and then Caps (Selector).Owner < Depth
          then Stack (Caps (Selector).Owner).State.Payload.Class = Frames_Payload)
   is
   begin
      null;
   end Ordered_Parts;

   procedure Ordered_Popped
     (Stack   : Frame_Array;
      Depth   : Offset;
      Groups  : Offset;
      Objects : Offset;
      L       : Link_Counts;
      Used    : Offset;
      Caps    : Capture_Set;
      Bd      : Boolean)
   with
     Ghost,
     Relaxed_Initialization => Stack,
     Pre  =>
       Ordered (Stack, Depth, Groups, Objects, L, Used, Caps, Bd)
       and then Depth > 0
       and then Groups = Stack (Depth - 1).Base_Groups,
     Post => Ordered (Stack, Depth - 1, Groups, Objects, L, Used, Caps, Bd)
   is
   begin
      null;
   end Ordered_Popped;

   procedure Captures_Popped (Stack : Frame_Array; Depth : Offset; Groups : Offset; C : Tally; Caps : Capture_Set)
   with
     Ghost,
     Relaxed_Initialization => Stack,
     Pre  =>
       Captures_Valid (Stack, Depth, Groups, C, Caps)
       and then Depth > 0
       and then Depth <= Stack'Length
       and then Stack'First = 0
       and then Stack (Depth - 1)'Initialized
       and then Groups = Stack (Depth - 1).Base_Groups,
     Post => Captures_Valid (Stack, Depth - 1, Groups, C, Caps)
   is
   begin
      null;
   end Captures_Popped;

   procedure Ordered_Regrouped
     (Stack    : Frame_Array;
      Depth    : Offset;
      Before   : Offset;
      After    : Offset;
      Objects  : Offset;
      L        : Link_Counts;
      Used     : Offset;
      Old_Caps : Capture_Set;
      Caps     : Capture_Set;
      Bd       : Boolean)
   with
     Ghost,
     Relaxed_Initialization => Stack,
     Pre  =>
       Ordered (Stack, Depth, Before, Objects, L, Used, Old_Caps, Bd)
       and then Before <= After
       and then
         (if Caps (Selector).Live and then Caps (Selector).Owner < Depth
          then
            (Old_Caps (Selector).Live and then Old_Caps (Selector).Owner = Caps (Selector).Owner)
            or else
              (Stack'First = 0
               and then Depth <= Stack'Length
               and then Stack (Caps (Selector).Owner)'Initialized
               and then Stack (Caps (Selector).Owner).State.Object.Class_Code = Bd_Class_Case_Structure
               and then Bd)),
     Post => Ordered (Stack, Depth, After, Objects, L, Used, Caps, Bd)
   is
   begin
      null;
   end Ordered_Regrouped;

   procedure Captures_Regrouped
     (Stack : Frame_Array; Depth : Offset; Before : Offset; After : Offset; C : Tally; Caps : Capture_Set)
   with
     Ghost,
     Relaxed_Initialization => Stack,
     Pre  => Captures_Valid (Stack, Depth, Before, C, Caps) and then Before <= After,
     Post => Captures_Valid (Stack, Depth, After, C, Caps)
   is
   begin
      null;
   end Captures_Regrouped;

   procedure Mark_Entry
     (Tag             : U8;
      Stack           : Frame_Array;
      Depth           : Offset;
      Groups          : Offset;
      Caps            : in out Capture_Set;
      C               : in out Tally;
      Text_Runs       : in out Text_Run_Table;
      Selector_Ranges : in out Selector_Range_Table;
      Bd              : Boolean)
   with
     Relaxed_Initialization => Stack,
     Pre  =>
       Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
       and then Captures_Valid (Stack, Depth, Groups, C, Caps)
       and then C.Text_Runs < Max_Rows
       and then C.Selector_Ranges < Max_Rows,
     Post =>
       Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
       and then Captures_Valid (Stack, Depth, Groups, C, Caps)
       and then C = (C'Old with delta Text_Runs => C.Text_Runs, Selector_Ranges => C.Selector_Ranges)
       and then C.Text_Runs in C.Text_Runs'Old .. C.Text_Runs'Old + 1
       and then C.Selector_Ranges in C.Selector_Ranges'Old .. C.Selector_Ranges'Old + 1
   is
      Entered  : Offset;
      Old_Caps : constant Capture_Set := Caps with Ghost;
      Opened   : constant Link_Counts := Links (C) with Ghost;
   begin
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
      pragma Assert (Links (C) = Opened);
      Ordered_Regrouped (Stack, Depth, Groups, Groups, C.Objects, Links (C), C.Strings, Old_Caps, Caps, Bd);
   end Mark_Entry;

   procedure Choose_Capture
     (Tag : U8; Stack : Frame_Array; Depth : Offset; Groups : Offset; Caps : in out Capture_Set; C : Tally; Bd : Boolean)
   with
     Relaxed_Initialization => Stack,
     Pre  =>
       Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
       and then Captures_Valid (Stack, Depth, Groups, C, Caps)
       and then Groups > 0
       and then
         (if Depth > 0
          then
            Stack'First = 0
            and then Depth <= Stack'Length
            and then Stack (Depth - 1)'Initialized
            and then Stack (Depth - 1).Base_Groups <= Groups - 1),
     Post =>
       Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
       and then Captures_Valid (Stack, Depth, Groups, C, Caps)
   is
      Class    : U16;
      Chosen   : Capture_Kind := Font_Runs;
      Choose   : Boolean := False;
      In_Pool  : Boolean := False;
      Old_Caps : constant Capture_Set := Caps with Ghost;
   begin
      if Depth > 0 then
         Class := Stack (Depth - 1).State.Object.Class_Code;
         if Tag = Group_Font_Run_List then
            Chosen := Font_Runs;
            Choose := True;
         elsif Bd
           and then Class = Bd_Class_Case_Structure
           and then Tag in Group_Selector_Range_List | Group_Selector_Range_List_Alt | Group_Selector_String_Pool
         then
            Chosen := Selector;
            Choose := True;
            In_Pool := Tag = Group_Selector_String_Pool;
         elsif Bd and then Tag = Group_Array_Index and then Class = Bd_Class_Array then
            Chosen := Array_Index;
            Choose := True;
         end if;
         if Choose and then not Caps (Chosen).Live then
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
            pragma Assert (Owned (Stack, Depth, Groups, Caps, Font_Runs));
            pragma Assert (Owned (Stack, Depth, Groups, Caps, Array_Index));
            pragma Assert (Owned (Stack, Depth, Groups, Caps, Selector));
         end if;
      end if;
      Ordered_Regrouped (Stack, Depth, Groups, Groups, C.Objects, Links (C), C.Strings, Old_Caps, Caps, Bd);
   end Choose_Capture;

   procedure Enter_Group
     (Tag             : U8;
      Stack           : Frame_Array;
      Depth           : Offset;
      Groups          : in out Offset;
      Caps            : in out Capture_Set;
      C               : in out Tally;
      Text_Runs       : in out Text_Run_Table;
      Selector_Ranges : in out Selector_Range_Table;
      Bd              : Boolean)
   with
     Relaxed_Initialization => Stack,
     Pre  =>
       Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
       and then Captures_Valid (Stack, Depth, Groups, C, Caps)
       and then Groups < Max_Offset
       and then C.Text_Runs < Max_Rows
       and then C.Selector_Ranges < Max_Rows,
     Post =>
       Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
       and then Captures_Valid (Stack, Depth, Groups, C, Caps)
       and then Groups = Groups'Old + 1
       and then C = (C'Old with delta Text_Runs => C.Text_Runs, Selector_Ranges => C.Selector_Ranges)
       and then C.Text_Runs in C.Text_Runs'Old .. C.Text_Runs'Old + 1
       and then C.Selector_Ranges in C.Selector_Ranges'Old .. C.Selector_Ranges'Old + 1
   is
   begin
      Ordered_Parts (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd);
      Ordered_Regrouped (Stack, Depth, Groups, Groups + 1, C.Objects, Links (C), C.Strings, Caps, Caps, Bd);
      Captures_Regrouped (Stack, Depth, Groups, Groups + 1, C, Caps);
      Groups := Groups + 1;
      Mark_Entry (Tag, Stack, Depth, Groups, Caps, C, Text_Runs, Selector_Ranges, Bd);
      Choose_Capture (Tag, Stack, Depth, Groups, Caps, C, Bd);
   end Enter_Group;

   procedure Sound_Relinked
     (Earlier : Object_State; Later : Object_State; Fewer : Link_Counts; More : Link_Counts; Used : Offset; Bd : Boolean)
   with
     Ghost,
     Pre  =>
       Frame_Sound (Earlier, Fewer, Used, Bd)
       and then Same_Class (Earlier, Later)
       and then Later.Payload = Earlier.Payload
       and then Linked (Later, More),
     Post => Frame_Sound (Later, More, Used, Bd)
   is
   begin
      null;
   end Sound_Relinked;

   procedure Ordered_Kept
     (Earlier  : Frame_Array;
      Later    : Frame_Array;
      Depth    : Offset;
      Groups   : Offset;
      Objects  : Offset;
      Fewer    : Link_Counts;
      Smaller  : Offset;
      L        : Link_Counts;
      Used     : Offset;
      Old_Caps : Capture_Set;
      Caps     : Capture_Set;
      Bd       : Boolean)
   with
     Ghost,
     Relaxed_Initialization => (Earlier, Later),
     Pre  =>
       Ordered (Earlier, Depth, Groups, Objects, Fewer, Smaller, Old_Caps, Bd)
       and then Earlier'First = 0
       and then Later'First = 0
       and then Later'Length = Earlier'Length
       and then Depth <= Later'Length
       and then (for all J in 0 .. Depth - 1 => Earlier (J)'Initialized and then Later (J)'Initialized)
       and then
         (for all J in 0 .. Depth - 1 =>
            Later (J).Base_Groups = Earlier (J).Base_Groups
            and then Later (J).Row = Earlier (J).Row
            and then Later (J).State.Object.Class_Code = Earlier (J).State.Object.Class_Code)
       and then (for all J in 0 .. Depth - 1 => Frame_Sound (Later (J).State, L, Used, Bd))
       and then
         (if Caps (Selector).Live
          then Old_Caps (Selector).Live and then Caps (Selector).Owner = Old_Caps (Selector).Owner),
     Post => Ordered (Later, Depth, Groups, Objects, L, Used, Caps, Bd)
   is
   begin
      Keys_Kept (Earlier, Later, Depth);
   end Ordered_Kept;

   procedure Leave_Font_Runs
     (Stack  : in out Frame_Array;
      Depth  : Offset;
      Groups : Offset;
      Caps   : in out Capture_Set;
      C      : in out Tally;
      Bd     : Boolean)
   with
     Relaxed_Initialization => Stack,
     Pre  =>
       Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
       and then Held (Stack, Depth, Groups, Caps, Font_Runs)
       and then Held (Stack, Depth, Groups, Caps, Array_Index)
       and then Held (Stack, Depth, Groups, Caps, Selector)
       and then Firsts_Valid (C, Caps)
       and then C.Details < Max_Rows,
     Post =>
       Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
       and then Owned (Stack, Depth, Groups, Caps, Font_Runs)
       and then Held (Stack, Depth, Groups, Caps, Array_Index)
       and then Held (Stack, Depth, Groups, Caps, Selector)
       and then Firsts_Valid (C, Caps)
       and then Caps (Array_Index) = Caps'Old (Array_Index)
       and then Caps (Selector) = Caps'Old (Selector)
       and then C.Details in C.Details'Old .. C.Details'Old + 1
       and then C.Text_Runs <= C.Text_Runs'Old
       and then C = (C'Old with delta Details => C.Details, Text_Runs => C.Text_Runs)
   is
      Entered  : constant Link_Counts := Links (C) with Ghost;
      Earlier  : constant Frame_Array := Stack with Ghost, Relaxed_Initialization;
      Old_Caps : constant Capture_Set := Caps with Ghost;
   begin
      if not Caps (Font_Runs).Live then
         return;
      end if;
      if Groups - Caps (Font_Runs).Base = 1 then
         Caps (Font_Runs).Entry_Row := None;
      end if;
      if Groups = Caps (Font_Runs).Base then
         Ordered_Parts (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd);
         Caps (Font_Runs).Live := False;
         End_Font_Runs (Stack (Caps (Font_Runs).Owner).State, Caps (Font_Runs).First, C);
         Sound_Relinked
           (Earlier (Caps (Font_Runs).Owner).State,
            Stack (Caps (Font_Runs).Owner).State,
            Entered,
            Links (C),
            C.Strings,
            Bd);
         Resound (Stack, Depth, Entered, Links (C), C.Strings, C.Strings, Bd, Caps (Font_Runs).Owner);
         Ordered_Kept
           (Earlier, Stack, Depth, Groups, C.Objects, Entered, C.Strings, Links (C), C.Strings, Old_Caps, Caps, Bd);
      else
         Ordered_Regrouped (Stack, Depth, Groups, Groups, C.Objects, Links (C), C.Strings, Old_Caps, Caps, Bd);
      end if;
   end Leave_Font_Runs;

   procedure End_Selector
     (Stack : in out Frame_Array; Depth : Offset; Owner : Offset; In_Pool : Boolean; First : Total; C : in out Tally)
   with
     Relaxed_Initialization => Stack,
     Pre  =>
       Stack'First = 0
       and then Owner < Depth
       and then Depth <= Stack'Length
       and then (for all J in 0 .. Depth - 1 => Stack (J)'Initialized)
       and then Stack (Owner).State.Payload.Class = Frames_Payload
       and then First <= (if In_Pool then C.Selector_Strings else C.Selector_Ranges),
     Post =>
       (for all J in 0 .. Depth - 1 => Stack (J)'Initialized)
       and then
         (for all J in 0 .. Depth - 1 => (if J /= Owner then Stack'Old (J)'Initialized and then Stack (J) = Stack'Old (J)))
       and then Stack (Owner).Row = Stack'Old (Owner).Row
       and then Stack (Owner).Base_Groups = Stack'Old (Owner).Base_Groups
       and then Same_Links (Stack'Old (Owner).State, Stack (Owner).State)
       and then C.Selector_Strings <= C.Selector_Strings'Old
       and then C.Selector_Ranges <= C.Selector_Ranges'Old
       and then C = (C'Old with delta Selector_Strings => C.Selector_Strings, Selector_Ranges => C.Selector_Ranges)
   is
   begin
      if In_Pool then
         End_Selector_Strings (Stack (Owner).State, First, C.Selector_Strings);
      else
         End_Selector_Ranges (Stack (Owner).State, First, C.Selector_Ranges);
      end if;
   end End_Selector;

   procedure Sound_But_One
     (Earlier : Frame_Array;
      Later   : Frame_Array;
      Depth   : Offset;
      Owner   : Offset;
      L       : Link_Counts;
      Used    : Offset;
      Bd      : Boolean)
   with
     Ghost,
     Relaxed_Initialization => (Earlier, Later),
     Pre  =>
       Earlier'First = 0
       and then Later'First = 0
       and then Later'Length = Earlier'Length
       and then Depth <= Later'Length
       and then Owner < Depth
       and then (for all J in 0 .. Depth - 1 => Earlier (J)'Initialized and then Later (J)'Initialized)
       and then (for all J in 0 .. Depth - 1 => Frame_Sound (Earlier (J).State, L, Used, Bd))
       and then (for all J in 0 .. Depth - 1 => (if J /= Owner then Later (J) = Earlier (J)))
       and then Same_Links (Earlier (Owner).State, Later (Owner).State)
       and then Earlier (Owner).State.Payload.Class = Frames_Payload,
     Post => (for all J in 0 .. Depth - 1 => Frame_Sound (Later (J).State, L, Used, Bd))
   is
   begin
      Links_Same (Earlier (Owner).State, Later (Owner).State, L);
      pragma Assert (Frame_Sound (Later (Owner).State, L, Used, Bd));
      for J in 0 .. Depth - 1 loop
         pragma Assert (if J /= Owner then Later (J).State = Earlier (J).State);
         pragma Loop_Invariant (for all K in 0 .. J => Frame_Sound (Later (K).State, L, Used, Bd));
      end loop;
   end Sound_But_One;

   procedure Leave_Selector
     (Stack  : in out Frame_Array;
      Depth  : Offset;
      Groups : Offset;
      Caps   : in out Capture_Set;
      C      : in out Tally;
      Bd     : Boolean)
   with
     Relaxed_Initialization => Stack,
     Pre  =>
       Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
       and then Held (Stack, Depth, Groups, Caps, Font_Runs)
       and then Held (Stack, Depth, Groups, Caps, Array_Index)
       and then Held (Stack, Depth, Groups, Caps, Selector)
       and then Firsts_Valid (C, Caps),
     Post =>
       Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
       and then Owned (Stack, Depth, Groups, Caps, Selector)
       and then Held (Stack, Depth, Groups, Caps, Array_Index)
       and then Held (Stack, Depth, Groups, Caps, Font_Runs)
       and then Firsts_Valid (C, Caps)
       and then Caps (Array_Index) = Caps'Old (Array_Index)
       and then Caps (Font_Runs) = Caps'Old (Font_Runs)
       and then C.Selector_Strings <= C.Selector_Strings'Old
       and then C.Selector_Ranges <= C.Selector_Ranges'Old
       and then
         C = (C'Old with delta Selector_Strings => C.Selector_Strings, Selector_Ranges => C.Selector_Ranges)
   is
      Earlier  : constant Frame_Array := Stack with Ghost, Relaxed_Initialization;
      Old_Caps : constant Capture_Set := Caps with Ghost;
   begin
      if not Caps (Selector).Live then
         return;
      end if;
      if Groups - Caps (Selector).Base = 1 then
         Caps (Selector).Entry_Row := None;
      end if;
      if Groups = Caps (Selector).Base then
         Ordered_Parts (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd);
         Caps (Selector).Live := False;
         End_Selector (Stack, Depth, Caps (Selector).Owner, Caps (Selector).In_Pool, Caps (Selector).First, C);
         Sound_But_One (Earlier, Stack, Depth, Caps (Selector).Owner, Links (C), C.Strings, Bd);
         Ordered_Kept
           (Earlier, Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Links (C), C.Strings, Old_Caps, Caps, Bd);
      else
         Ordered_Regrouped (Stack, Depth, Groups, Groups, C.Objects, Links (C), C.Strings, Old_Caps, Caps, Bd);
      end if;
   end Leave_Selector;

   function Payload_Row_Fits (Payload : Heap_Rows.Payload_Class; Row : Offset; L : Link_Counts) return Boolean is
     (case Payload is
        when No_Payload => True,
        when Constant_Payload => Row < L.Constants,
        when Frames_Payload => Row < L.Frame_Rows,
        when Signal_Payload => Row < L.Signals,
        when Primitive_Payload => Row < L.Primitives,
        when Foreign_Call_Payload => Row < L.Calls,
        when Numeric_Range_Payload => Row < L.Numerics,
        when Graph_Payload => Row < L.Graphs);

   procedure Fresh_Sound
     (S           : Object_State;
      Payload     : Heap_Rows.Payload_Class;
      Payload_Row : Row_Index;
      L           : Link_Counts;
      Used        : Offset;
      Bd          : Boolean)
   with
     Ghost,
     Pre  =>
       Payload = Heap_Rows.Payload_Of (Bd, S.Object.Class_Code)
       and then S.Payload = Initial_Payload (Payload)
       and then S.Object.Bounds = None
       and then S.Object.Color = None
       and then S.Object.Detail = None
       and then S.Object.Payload = (if Payload = No_Payload then None else I32 (Payload_Row))
       and then Payload_Row_Fits (Payload, Payload_Row, L),
     Post => Frame_Sound (S, L, Used, Bd)
   is
   begin
      null;
   end Fresh_Sound;

   procedure Push_Frame
     (Stack       : in out Frame_Array;
      Depth       : in out Offset;
      Groups      : Offset;
      Caps        : Capture_Set;
      Bd          : Boolean;
      Row         : Row_Index;
      Class       : U16;
      Oid         : U32;
      At_Offset   : U32;
      Payload_Row : Row_Index;
      Fewer       : Link_Counts;
      More        : Link_Counts;
      Used        : Offset)
   with
     Relaxed_Initialization => Stack,
     Pre  =>
       Depth < Stack'Length
       and then Ordered (Stack, Depth, Groups, Row, Fewer, Used, Caps, Bd)
       and then Covers (Fewer, More)
       and then Payload_Row_Fits (Heap_Rows.Payload_Of (Bd, Class), Payload_Row, More)
       and then Owned (Stack, Depth, Groups, Caps, Font_Runs)
       and then Owned (Stack, Depth, Groups, Caps, Array_Index)
       and then Owned (Stack, Depth, Groups, Caps, Selector),
     Post =>
       Depth = Depth'Old + 1
       and then Ordered (Stack, Depth, Groups, Row + 1, More, Used, Caps, Bd)
       and then Owned (Stack, Depth, Groups, Caps, Font_Runs)
       and then Owned (Stack, Depth, Groups, Caps, Array_Index)
       and then Owned (Stack, Depth, Groups, Caps, Selector)
   is
      Payload : constant Heap_Rows.Payload_Class := Heap_Rows.Payload_Of (Bd, Class);
      Earlier : constant Frame_Array := Stack with Ghost, Relaxed_Initialization;
      Parent  : I32 := None;
      Top     : U32 := 0;
      Left    : U32 := 0;
   begin
      if Depth > 0 then
         Parent := I32 (Stack (Depth - 1).Row);
         Top := Stack (Depth - 1).State.Top;
         Left := Stack (Depth - 1).State.Left;
      end if;
      Stack (Depth) :=
        (Row         => Row,
         Parent      => Parent,
         Base_Groups => Groups,
         State       =>
           (Object  =>
              (Zero_Object
               with delta
                 Oid        => Oid,
                 Class_Code => Class,
                 Offset     => At_Offset,
                 Payload    => (if Payload = No_Payload then None else I32 (Payload_Row))),
            Color   => Zero_Color,
            Detail  => Zero_Detail,
            Payload => Initial_Payload (Payload),
            Top     => Top,
            Left    => Left));
      Keys_Pushed (Earlier, Stack, Depth);
      Fresh_Sound (Stack (Depth).State, Payload, Payload_Row, More, Used, Bd);
      Depth := Depth + 1;
      Resound (Stack, Depth, Fewer, More, Used, Used, Bd, Depth - 1);
   end Push_Frame;

   procedure Top_Plain
     (A                : Bytes;
      K                : Cursor;
      Stack            : in out Frame_Array;
      Depth            : Offset;
      Groups           : Offset;
      Caps             : Capture_Set;
      Bd               : Boolean;
      Bounds           : in out Bounds_Table;
      Refs             : in out Ref_Table;
      Text_Runs        : in out Text_Run_Table;
      Items            : in out Item_Table;
      Selector_Ranges  : in out Selector_Range_Table;
      Selector_Strings : in out Selector_String_Table;
      Plot_Names       : in out Plot_Name_Table;
      Plot_Colors      : in out Plot_Color_Table;
      Strings          : in out Bytes;
      C                : in out Tally)
   with
     Relaxed_Initialization => Stack,
     Pre  =>
       Depth > 0
       and then Framed (A, K)
       and then Within (C, Before (K))
       and then Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
       and then Captures_Valid (Stack, Depth, Groups, C, Caps)
       and then Placed (Refs, Items, Selector_Strings, Plot_Names, Plot_Colors, C),
     Post =>
       Within (C, After (K))
       and then Advanced (C'Old, C)
       and then Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
       and then Captures_Valid (Stack, Depth, Groups, C, Caps)
       and then Placed (Refs, Items, Selector_Strings, Plot_Names, Plot_Colors, C)
   is
      Entered : constant Link_Counts := Links (C) with Ghost;
      Used    : constant Offset := C.Strings with Ghost;
      Earlier : constant Frame_Array := Stack with Ghost, Relaxed_Initialization;
   begin
      Ordered_Parts (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd);
      Plain_Record
        (A,
         K,
         Caps,
         Depth - 1,
         Stack (Depth - 1).Row,
         Stack (Depth - 1).State,
         Bounds,
         Refs,
         Text_Runs,
         Items,
         Selector_Ranges,
         Selector_Strings,
         Plot_Names,
         Plot_Colors,
         Strings,
         C);
      pragma Assert (for all J in 0 .. Depth - 1 => Stack (J)'Initialized);
      pragma Assert (Frame_Sound (Stack (Depth - 1).State, Links (C), C.Strings, Bd));
      Resound (Stack, Depth, Entered, Links (C), Used, C.Strings, Bd, Depth - 1);
      Ordered_Kept (Earlier, Stack, Depth, Groups, C.Objects, Entered, Used, Links (C), C.Strings, Caps, Caps, Bd);
   end Top_Plain;

   procedure Within_Grows (C : Tally; Smaller : Offset; Larger : Offset) with
     Ghost,
     Pre  => Within (C, Smaller) and then Smaller <= Larger and then Larger <= Max_Walked,
     Post => Within (C, Larger)
   is
   begin
      null;
   end Within_Grows;

   procedure Walk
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

      function Here return Cursor is (Lo => Lo, Hi => Hi, P => P, Next => Next, Walked => Walked, Bd => Bd);

      function Framed return Boolean is (Heap_Records.Framed (A, Here));

      function Before return Offset is (Heap_Records.Before (Here)) with
        Pre => Framed;

      function After return Offset is (Heap_Records.After (Here)) with
        Pre => Framed;

      function Placed return Boolean is
        (Heap_Section.Placed (Refs, Items, Selector_Strings, Plot_Names, Plot_Colors, C)
         and then Objects_Within (Objects, C.Objects, Links (C))
         and then Constants_Within (Constants, C.Constants, C.Strings)
         and then Calls_Within (Calls, C.Calls, C.Strings));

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
          and then Heap_Section.Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
          and then Heap_Section.Captures_Valid (Stack, Depth, Groups, C, Caps)
          and then Counted (P),
        Post =>
          Placed
          and then Within (C, After)
          and then Heap_Section.Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
          and then Heap_Section.Captures_Valid (Stack, Depth, Groups, C, Caps)
          and then Counted (Next)
          and then (if Roomy then Stack_Overflow = Stack_Overflow'Old)
      is
         Class       : constant U16 := Be16 (A, P + Header_Kind_At);
         Oid         : constant U32 :=
           (if Header = Header_Length_Wide
            then Be32 (A, P + Header_Wide_Oid_At)
            else U32 (Be16 (A, P + Header_Oid_At)));
         Payload     : constant Heap_Rows.Payload_Class := Heap_Rows.Payload_Of (Bd, Class);
         Object_Row  : Offset;
         Payload_Row : Offset := 0;
         Opened      : constant Link_Counts := Links (C);
         Entry_Rows  : constant Tally := C with Ghost;
      begin
         if Depth >= Stack'Length then
            Stack_Overflow := True;
            return;
         end if;
         Reserve_Object (Objects, C.Objects, Links (C));
         Reserve_Payload (Payload, C.Strings, Constants, C.Constants, Calls, C.Calls);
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
         Objects_Grow (Objects, C.Objects, Opened, Links (C));
         Refs_Grow (Refs, C.Refs, Entry_Rows.Objects, C.Objects);
         Names_Widen (Plot_Names, C.Plot_Names, Entry_Rows.Graphs, C.Graphs, C.Strings);
         Colors_Widen (Plot_Colors, C.Plot_Colors, Entry_Rows.Graphs, C.Graphs);
         Push_Frame
           (Stack,
            Depth,
            Groups,
            Caps,
            Bd,
            Object_Row,
            Class,
            Oid,
            U32 (P - Lo),
            Payload_Row,
            Opened,
            Links (C),
            C.Strings);
      end Open_Object;

      procedure Open_Group with
        Pre  =>
          Placed
          and then Framed
          and then Within (C, Before)
          and then Heap_Section.Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
          and then Heap_Section.Captures_Valid (Stack, Depth, Groups, C, Caps)
          and then Groups <= P - Lo,
        Post =>
          Placed
          and then Within (C, After)
          and then Heap_Section.Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
          and then Heap_Section.Captures_Valid (Stack, Depth, Groups, C, Caps)
          and then Groups <= Next - Lo
          and then C.Objects = C.Objects'Old
      is
      begin
         Enter_Group (A (P + Id_At), Stack, Depth, Groups, Caps, C, Text_Runs, Selector_Ranges, Bd);
      end Open_Group;

      procedure Close_Object with
        Pre  =>
          Placed
          and then Framed
          and then Heap_Section.Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
          and then Heap_Section.Captures_Valid (Stack, Depth, Groups, C, Caps)
          and then Depth > 0
          and then Groups = Stack (Depth - 1).Base_Groups,
        Post => Placed and then Heap_Section.Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd) and then Heap_Section.Captures_Valid (Stack, Depth, Groups, C, Caps) and then Depth = Depth'Old - 1
      is
      begin
         Ordered_Parts (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd);
         Store_Object (Stack (Depth - 1), U32 (Next - Lo), C.Objects, Links (C), Objects, Colors, Details);
         Store_Payload
           (Stack (Depth - 1).State,
            C.Strings,
            C.Constants,
            C.Calls,
            Constants,
            Frame_Rows,
            Signals,
            Primitives,
            Calls,
            Numerics,
            Graphs);
         Ordered_Popped (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd);
         Captures_Popped (Stack, Depth, Groups, C, Caps);
         Depth := Depth - 1;
      end Close_Object;

      procedure Close_Group with
        Pre  =>
          Placed
          and then Framed
          and then Within (C, Before)
          and then Heap_Section.Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
          and then Heap_Section.Captures_Valid (Stack, Depth, Groups, C, Caps)
          and then Groups > 0
          and then (if Depth > 0 then Groups /= Stack (Depth - 1).Base_Groups),
        Post =>
          Placed
          and then Within (C, After)
          and then Heap_Section.Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
          and then Heap_Section.Captures_Valid (Stack, Depth, Groups, C, Caps)
          and then Groups = Groups'Old - 1
          and then C.Objects = C.Objects'Old
      is
         Entered : constant Link_Counts := Links (C) with Ghost;
      begin
         Groups := Groups - 1;
         if Caps (Array_Index).Live and then Groups = Caps (Array_Index).Base then
            Caps (Array_Index).Live := False;
         end if;
         Leave_Font_Runs (Stack, Depth, Groups, Caps, C, Bd);
         Objects_Grow (Objects, C.Objects, Entered, Links (C));
         Leave_Selector (Stack, Depth, Groups, Caps, C, Bd);
      end Close_Group;

      procedure Close_Scope with
        Pre  =>
          Placed
          and then Framed
          and then Within (C, Before)
          and then Heap_Section.Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
          and then Heap_Section.Captures_Valid (Stack, Depth, Groups, C, Caps)
          and then Groups <= P - Lo,
        Post =>
          Placed
          and then Within (C, After)
          and then Heap_Section.Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
          and then Heap_Section.Captures_Valid (Stack, Depth, Groups, C, Caps)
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

      procedure Top_Record with
        Pre  =>
          Placed and then Framed and then Within (C, Before) and then Heap_Section.Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd) and then Heap_Section.Captures_Valid (Stack, Depth, Groups, C, Caps) and then Depth > 0,
        Post =>
          Placed
          and then Within (C, After)
          and then Heap_Section.Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
          and then Heap_Section.Captures_Valid (Stack, Depth, Groups, C, Caps)
          and then C.Objects = C.Objects'Old
          and then Depth = Depth'Old
      is
         Entered : constant Link_Counts := Links (C) with Ghost;
         Used    : constant Offset := C.Strings with Ghost;
      begin
         Top_Plain
           (A,
            Here,
            Stack,
            Depth,
            Groups,
            Caps,
            Bd,
            Bounds,
            Refs,
            Text_Runs,
            Items,
            Selector_Ranges,
            Selector_Strings,
            Plot_Names,
            Plot_Colors,
            Strings,
            C);
         Objects_Grow (Objects, C.Objects, Entered, Links (C));
         Constants_Grow (Constants, C.Constants, Used, C.Strings);
         Calls_Grow (Calls, C.Calls, Used, C.Strings);
      end Top_Record;

      procedure Finish (Limit : Offset) with
        Pre  =>
          Placed
          and then Within (C, Limit)
          and then Lo <= Hi
          and then Hi - Lo <= Max_Walked
          and then Heap_Section.Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd)
          and then Heap_Section.Captures_Valid (Stack, Depth, Groups, C, Caps),
        Post => Placed and then Within (C, Limit) and then C.Objects = C.Objects'Old
      is
      begin
         Ordered_Parts (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd);
         pragma Assert (Firsts_Valid (C, Caps));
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
            pragma Loop_Invariant (Placed);
            Store_Object
              (Stack (J),
               (if Stack (J).State.Object.End_Field = 0 then U32 (Hi - Lo) else Stack (J).State.Object.End_Field),
               C.Objects,
               Links (C),
               Objects,
               Colors,
               Details);
            Store_Payload
              (Stack (J).State,
               C.Strings,
               C.Constants,
               C.Calls,
               Constants,
               Frame_Rows,
               Signals,
               Primitives,
               Calls,
               Numerics,
               Graphs);
         end loop;
      end Finish;

   begin
      while Next < Hi loop
         pragma Loop_Invariant (Next >= Lo + First_Record and then Next <= Hi);
         pragma Loop_Invariant (Within (C, Walked + (Next - Lo - First_Record)));
         pragma Loop_Invariant (Heap_Section.Ordered (Stack, Depth, Groups, C.Objects, Links (C), C.Strings, Caps, Bd) and then Heap_Section.Captures_Valid (Stack, Depth, Groups, C, Caps));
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
      Within_Grows (C, Walked + (Next - Lo - First_Record), Walked + (Hi - Lo));
      Finish (Walked + (Hi - Lo));
   end Walk;

end Lw.Heap_Section;
