with Lw.Consistency;
with Lw.Heap;
with Lw.Heap_Rows;
with Lw.Records;
with Lw.Tables;

package Lw.Heap_Records with
  Pure,
  Always_Terminates
is

   use Lw.Consistency;
   use Lw.Heap;
   use all type Lw.Heap_Rows.Payload_Class;

   subtype Object_Table is Heap_Rows.Object_Table;
   subtype Bounds_Table is Heap_Rows.Bounds_Table;
   subtype Ref_Table is Heap_Rows.Ref_Table;
   subtype Text_Run_Table is Heap_Rows.Text_Run_Table;
   subtype Item_Table is Heap_Rows.Item_Table;
   subtype Selector_Range_Table is Heap_Rows.Selector_Range_Table;
   subtype Selector_String_Table is Heap_Rows.Selector_String_Table;
   subtype Plot_Name_Table is Heap_Rows.Plot_Name_Table;
   subtype Plot_Color_Table is Heap_Rows.Plot_Color_Table;
   subtype Constant_Table is Heap_Rows.Constant_Table;
   subtype Foreign_Call_Table is Heap_Rows.Foreign_Call_Table;

   type Cursor is record
      Lo     : Offset;
      Hi     : Offset;
      P      : Offset;
      Next   : Offset;
      Walked : Offset;
      Bd     : Boolean;
   end record;

   function Spanned (K : Cursor) return Boolean is
     (K.Lo + Records.First_Record <= K.P
      and then K.P < K.Hi
      and then K.Walked <= Max_Walked
      and then K.Hi - K.Lo <= Max_Walked - K.Walked
      and then K.Next - K.P >= Records.Pair_Length
      and then K.Next <= K.Hi);

   function Framed (A : Bytes; K : Cursor) return Boolean is
     (Spanned (K) and then K.Hi <= A'Length and then K.Next - K.P = Records.Record_Length (A, K.P, K.Hi));

   function Before (K : Cursor) return Offset is (K.Walked + (K.P - K.Lo - Records.First_Record)) with
     Pre => Spanned (K);

   function After (K : Cursor) return Offset is (K.Walked + (K.Next - K.Lo - Records.First_Record)) with
     Pre => Spanned (K);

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

   function Same_Class (Earlier : Object_State; Later : Object_State) return Boolean is
     (Later.Payload.Class = Earlier.Payload.Class
      and then Later.Object.Class_Code = Earlier.Object.Class_Code
      and then Later.Object.Payload = Earlier.Object.Payload);

   function Same_Links (Earlier : Object_State; Later : Object_State) return Boolean is
     (Same_Class (Earlier, Later)
      and then Later.Object.Bounds = Earlier.Object.Bounds
      and then Later.Object.Color = Earlier.Object.Color
      and then Later.Object.Detail = Earlier.Object.Detail);

   type Link_Counts is record
      Bounds     : Offset;
      Colors     : Offset;
      Details    : Offset;
      Constants  : Offset;
      Frame_Rows : Offset;
      Signals    : Offset;
      Primitives : Offset;
      Calls      : Offset;
      Numerics   : Offset;
      Graphs     : Offset;
   end record;

   function Links (C : Tally) return Link_Counts is
     (Bounds     => C.Bounds,
      Colors     => C.Colors,
      Details    => C.Details,
      Constants  => C.Constants,
      Frame_Rows => C.Frame_Rows,
      Signals    => C.Signals,
      Primitives => C.Primitives,
      Calls      => C.Calls,
      Numerics   => C.Numerics,
      Graphs     => C.Graphs);

   function Covers (Fewer : Link_Counts; More : Link_Counts) return Boolean is
     (Fewer.Bounds <= More.Bounds
      and then Fewer.Colors <= More.Colors
      and then Fewer.Details <= More.Details
      and then Fewer.Constants <= More.Constants
      and then Fewer.Frame_Rows <= More.Frame_Rows
      and then Fewer.Signals <= More.Signals
      and then Fewer.Primitives <= More.Primitives
      and then Fewer.Calls <= More.Calls
      and then Fewer.Numerics <= More.Numerics
      and then Fewer.Graphs <= More.Graphs);

   function Linked (S : Object_State; L : Link_Counts) return Boolean is
     (Optional_Row (S.Object.Bounds, L.Bounds)
      and then Optional_Row (S.Object.Color, L.Colors)
      and then Optional_Row (S.Object.Detail, L.Details)
      and then
        (case S.Payload.Class is
           when No_Payload => S.Object.Payload = None,
           when Constant_Payload => Row_Within (S.Object.Payload, L.Constants),
           when Frames_Payload => Row_Within (S.Object.Payload, L.Frame_Rows),
           when Signal_Payload => Row_Within (S.Object.Payload, L.Signals),
           when Primitive_Payload => Row_Within (S.Object.Payload, L.Primitives),
           when Foreign_Call_Payload => Row_Within (S.Object.Payload, L.Calls),
           when Numeric_Range_Payload => Row_Within (S.Object.Payload, L.Numerics),
           when Graph_Payload => Row_Within (S.Object.Payload, L.Graphs)));

   procedure Links_Same (Earlier : Object_State; Later : Object_State; L : Link_Counts) with
     Ghost,
     Pre  => Linked (Earlier, L) and then Same_Links (Earlier, Later),
     Post => Linked (Later, L);

   procedure Linked_Grows (S : Object_State; Fewer : Link_Counts; More : Link_Counts) with
     Ghost,
     Pre  => Linked (S, Fewer) and then Covers (Fewer, More),
     Post => Linked (S, More);

   function Row_Linked (Object : Tables.Object_Row; Row : Offset; L : Link_Counts) return Boolean is
     (Object.Parent >= None
      and then I64 (Object.Parent) < Row
      and then Optional_Row (Object.Bounds, L.Bounds)
      and then Optional_Row (Object.Color, L.Colors)
      and then Optional_Row (Object.Detail, L.Details));

   function Objects_Within (Objects : Object_Table; Count : Offset; L : Link_Counts) return Boolean is
     (for all R in 0 .. Offset'Min (Count, Objects'Length) - 1 => Row_Linked (Objects (R), R, L));

   procedure Objects_Grow (Objects : Object_Table; Count : Offset; Fewer : Link_Counts; More : Link_Counts) with
     Ghost,
     Pre  => Objects_Within (Objects, Count, Fewer) and then Covers (Fewer, More),
     Post => Objects_Within (Objects, Count, More);

   function Texts_Placed (S : Object_State; Used : Offset) return Boolean is
     (case S.Payload.Class is
        when Constant_Payload =>
          Span_Within (S.Payload.Constant_Value.Text_At, S.Payload.Constant_Value.Text_Len, Used),
        when Foreign_Call_Payload =>
          Span_Within (S.Payload.Call.Library_Path_At, S.Payload.Call.Library_Path_Len, Used)
          and then Span_Within (S.Payload.Call.Entry_Point_At, S.Payload.Call.Entry_Point_Len, Used),
        when others => True);

   function Same_Texts (Earlier : Object_State; Later : Object_State) return Boolean is
     (Later.Payload.Class = Earlier.Payload.Class
      and then
        (case Later.Payload.Class is
           when Constant_Payload =>
             Later.Payload.Constant_Value.Text_At = Earlier.Payload.Constant_Value.Text_At
             and then Later.Payload.Constant_Value.Text_Len = Earlier.Payload.Constant_Value.Text_Len,
           when Foreign_Call_Payload =>
             Later.Payload.Call.Library_Path_At = Earlier.Payload.Call.Library_Path_At
             and then Later.Payload.Call.Library_Path_Len = Earlier.Payload.Call.Library_Path_Len
             and then Later.Payload.Call.Entry_Point_At = Earlier.Payload.Call.Entry_Point_At
             and then Later.Payload.Call.Entry_Point_Len = Earlier.Payload.Call.Entry_Point_Len,
           when others => True));

   procedure Texts_Kept (Earlier : Object_State; Later : Object_State; Smaller : Offset; Larger : Offset) with
     Ghost,
     Pre  => Texts_Placed (Earlier, Smaller) and then Smaller <= Larger and then Same_Texts (Earlier, Later),
     Post => Texts_Placed (Later, Larger);

   procedure Texts_Grow (S : Object_State; Smaller : Offset; Larger : Offset) with
     Ghost,
     Pre  => Texts_Placed (S, Smaller) and then Smaller <= Larger,
     Post => Texts_Placed (S, Larger);

   function Constants_Within (Rows : Constant_Table; Count : Offset; Used : Offset) return Boolean is
     (for all R in 0 .. Offset'Min (Count, Rows'Length) - 1 => Span_Within (Rows (R).Text_At, Rows (R).Text_Len, Used));

   function Calls_Within (Rows : Foreign_Call_Table; Count : Offset; Used : Offset) return Boolean is
     (for all R in 0 .. Offset'Min (Count, Rows'Length) - 1 =>
        Span_Within (Rows (R).Library_Path_At, Rows (R).Library_Path_Len, Used)
        and then Span_Within (Rows (R).Entry_Point_At, Rows (R).Entry_Point_Len, Used));

   procedure Constants_Grow (Rows : Constant_Table; Count : Offset; Smaller : Offset; Larger : Offset) with
     Ghost,
     Pre  => Constants_Within (Rows, Count, Smaller) and then Smaller <= Larger,
     Post => Constants_Within (Rows, Count, Larger);

   procedure Calls_Grow (Rows : Foreign_Call_Table; Count : Offset; Smaller : Offset; Larger : Offset) with
     Ghost,
     Pre  => Calls_Within (Rows, Count, Smaller) and then Smaller <= Larger,
     Post => Calls_Within (Rows, Count, Larger);

   function Advanced (Earlier : Tally; Later : Tally) return Boolean is
     (Later
      = (Earlier
         with delta
           Bounds           => Later.Bounds,
           Colors           => Later.Colors,
           Details          => Later.Details,
           Refs             => Later.Refs,
           Items            => Later.Items,
           Selector_Strings => Later.Selector_Strings,
           Plot_Names       => Later.Plot_Names,
           Plot_Colors      => Later.Plot_Colors,
           Strings          => Later.Strings)
      and then Later.Bounds >= Earlier.Bounds
      and then Later.Colors >= Earlier.Colors
      and then Later.Details >= Earlier.Details
      and then Later.Refs >= Earlier.Refs
      and then Later.Items >= Earlier.Items
      and then Later.Selector_Strings >= Earlier.Selector_Strings
      and then Later.Plot_Names >= Earlier.Plot_Names
      and then Later.Plot_Colors >= Earlier.Plot_Colors
      and then Later.Strings >= Earlier.Strings);

   function Items_Within (Items : Item_Table; Count : Offset; Used : Offset) return Boolean is
     (for all R in 0 .. Offset'Min (Count, Items'Length) - 1 =>
        Span_Within (Items (R).Text_At, Items (R).Text_Len, Used));

   function Pool_Within (Rows : Selector_String_Table; Count : Offset; Used : Offset) return Boolean is
     (for all R in 0 .. Offset'Min (Count, Rows'Length) - 1 => Span_Within (Rows (R).Text_At, Rows (R).Text_Len, Used));

   function Refs_Within (Refs : Ref_Table; Count : Offset; Objects : Offset) return Boolean is
     (for all R in 0 .. Offset'Min (Count, Refs'Length) - 1 => Offset (Refs (R).Owner) < Objects);

   function Names_Within (Rows : Plot_Name_Table; Count : Offset; Graphs : Offset; Used : Offset) return Boolean is
     (for all R in 0 .. Offset'Min (Count, Rows'Length) - 1 =>
        Offset (Rows (R).Owner) < Graphs and then Span_Within (Rows (R).Text_At, Rows (R).Text_Len, Used));

   function Colors_Within (Rows : Plot_Color_Table; Count : Offset; Graphs : Offset) return Boolean is
     (for all R in 0 .. Offset'Min (Count, Rows'Length) - 1 => Offset (Rows (R).Owner) < Graphs);

   procedure Items_Grow (Items : Item_Table; Count : Offset; Smaller : Offset; Larger : Offset) with
     Ghost,
     Pre  => Items_Within (Items, Count, Smaller) and then Smaller <= Larger,
     Post => Items_Within (Items, Count, Larger);

   procedure Pool_Grow (Rows : Selector_String_Table; Count : Offset; Smaller : Offset; Larger : Offset) with
     Ghost,
     Pre  => Pool_Within (Rows, Count, Smaller) and then Smaller <= Larger,
     Post => Pool_Within (Rows, Count, Larger);

   procedure Names_Grow
     (Rows : Plot_Name_Table; Count : Offset; Graphs : Offset; Smaller : Offset; Larger : Offset)
   with
     Ghost,
     Pre  => Names_Within (Rows, Count, Graphs, Smaller) and then Smaller <= Larger,
     Post => Names_Within (Rows, Count, Graphs, Larger);

   procedure Names_Widen (Rows : Plot_Name_Table; Count : Offset; Fewer : Offset; More : Offset; Used : Offset) with
     Ghost,
     Pre  => Names_Within (Rows, Count, Fewer, Used) and then Fewer <= More,
     Post => Names_Within (Rows, Count, More, Used);

   procedure Colors_Widen (Rows : Plot_Color_Table; Count : Offset; Fewer : Offset; More : Offset) with
     Ghost,
     Pre  => Colors_Within (Rows, Count, Fewer) and then Fewer <= More,
     Post => Colors_Within (Rows, Count, More);

   procedure Refs_Grow (Refs : Ref_Table; Count : Offset; Fewer : Offset; More : Offset) with
     Ghost,
     Pre  => Refs_Within (Refs, Count, Fewer) and then Fewer <= More,
     Post => Refs_Within (Refs, Count, More);

   procedure Add (Count : in out Total; Row : out Offset) with
     Inline,
     Pre  => Count < Max_Rows,
     Post => Row = Count'Old and then Count = Count'Old + 1;

   procedure End_Font_Runs (F : in out Object_State; First : Total; C : in out Tally) with
     Pre  => First <= C.Text_Runs and then C.Details < Max_Rows and then Linked (F, Links (C)),
     Post =>
       C = (C'Old with delta Details => C.Details, Text_Runs => C.Text_Runs)
       and then C.Text_Runs <= C'Old.Text_Runs
       and then C.Details in C'Old.Details .. C'Old.Details + 1
       and then Same_Class (F'Old, F)
       and then F.Payload = F'Old.Payload
       and then Linked (F, Links (C));

   procedure End_Selector_Strings (F : in out Object_State; First : Total; Count : in out Total) with
     Pre  => First <= Count and then F.Payload.Class = Frames_Payload,
     Post =>
       Count <= Count'Old
       and then Same_Class (F'Old, F)
       and then Same_Links (F'Old, F);

   procedure End_Selector_Ranges (F : in out Object_State; First : Total; Count : in out Total) with
     Pre  => First <= Count and then F.Payload.Class = Frames_Payload,
     Post =>
       Count <= Count'Old
       and then Same_Class (F'Old, F)
       and then Same_Links (F'Old, F);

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
       and then Pool_Within (Selector_Strings, C.Selector_Strings, C.Strings);

   procedure Record_Opcode
     (A          : Bytes;
      K          : Cursor;
      F          : in out Object_State;
      Bounds     : in out Bounds_Table;
      Items      : in out Item_Table;
      Plot_Names : in out Plot_Name_Table;
      Strings    : in out Bytes;
      C          : in out Tally)
   with
     Pre  =>
       Framed (A, K)
       and then A (K.P) = Records.Lead_Record
       and then Within (C, Before (K))
       and then Linked (F, Links (C))
       and then Texts_Placed (F, C.Strings)
       and then Items_Within (Items, C.Items, C.Strings)
       and then Names_Within (Plot_Names, C.Plot_Names, C.Graphs, C.Strings),
     Post =>
       Within (C, After (K))
       and then
         C
         = (C'Old
            with delta
              Bounds     => C.Bounds,
              Details    => C.Details,
              Items      => C.Items,
              Plot_Names => C.Plot_Names,
              Strings    => C.Strings)
       and then C.Bounds >= C'Old.Bounds
       and then C.Details >= C'Old.Details
       and then C.Items >= C'Old.Items
       and then C.Plot_Names >= C'Old.Plot_Names
       and then C.Strings >= C'Old.Strings
       and then Same_Class (F'Old, F)
       and then Linked (F, Links (C))
       and then Texts_Placed (F, C.Strings)
       and then Items_Within (Items, C.Items, C.Strings)
       and then Names_Within (Plot_Names, C.Plot_Names, C.Graphs, C.Strings);

   procedure Reference (A : Bytes; K : Cursor; Owner : Row_Index; Refs : in out Ref_Table; C : in out Tally) with
     Pre  =>
       Framed (A, K)
       and then Within (C, Before (K))
       and then Owner < C.Objects
       and then Refs_Within (Refs, C.Refs, C.Objects),
     Post =>
       Within (C, After (K))
       and then C = (C'Old with delta Refs => C.Refs)
       and then C.Refs >= C'Old.Refs
       and then Refs_Within (Refs, C.Refs, C.Objects);

   procedure Attribute_Record
     (A           : Bytes;
      K           : Cursor;
      F           : in out Object_State;
      Plot_Colors : in out Plot_Color_Table;
      Strings     : in out Bytes;
      C           : in out Tally)
   with
     Pre  =>
       Framed (A, K)
       and then Within (C, Before (K))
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
       and then Colors_Within (Plot_Colors, C.Plot_Colors, C.Graphs);

end Lw.Heap_Records;
