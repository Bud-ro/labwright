with Lw.Rows;  use Lw.Rows;
with Lw.Build; use Lw.Build;
with Lw.Rules;

package Lw.Types with
  Pure,
  Always_Terminates
is

   type Shape is (Empty_Shape, Numeric, Enumeration, Text_Shape, Array_Shape, Cluster, Func, Measure, Refnum, Pointer,
                  Typedef, Poly, Tag, Other, Block_Shape, Block_Of, Holder, Map_Shape, Unit_Shape);

   function Code (S : Shape) return U8 is (U8 (Shape'Pos (S)));

   type Grammar is (Pool_Grammar, Inline_Grammar, Variant_Grammar);

   function Code (G : Grammar) return U32 is (U32 (Grammar'Pos (G)));

   type Properties is record
      Numeric    : Boolean;
      Enumerated : Boolean;
   end record;

   function Properties_Of (Form : Grammar) return Properties is
     ((Numeric => Form /= Inline_Grammar, Enumerated => Form = Pool_Grammar));

   Flattened_Properties : constant Properties := (Numeric => True, Enumerated => False);

   type Code_Byte is
     (Void_Type, I8, I16, I32, I64, U8_Code, U16_Code, U32_Code, U64_Code, Sgl, Dbl, Ext, Complex_Sgl, Complex_Dbl,
      Complex_Ext, Enum_U8, Enum_U16, Enum_U32, Unit_Sgl, Unit_Dbl, Unit_Ext, Unit_Complex_Sgl, Unit_Complex_Dbl,
      Unit_Complex_Ext, Boolean_U16, Boolean_Code, String_Code, Path, Picture, C_String, Pascal_String, Tag_Code,
      Sub_String, Array_Code, Array_Data_Pointer, Sub_Array, Cluster_Code, Variant, Measure_Data,
      Complex_Fixed_Point, Fixed_Point, Block, Type_Block, Void_Block, Aligned_Block, Repeated_Block,
      Alignment_Marker, Refnum_Code, Set_Code, Map_Code, Ptr, Ptr_To, Function_Code, Type_Def, Poly_Vi);

   Code_Value : constant array (Code_Byte) of U8 :=
     [Void_Type => 16#00#, I8 => 16#01#, I16 => 16#02#, I32 => 16#03#, I64 => 16#04#, U8_Code => 16#05#,
      U16_Code => 16#06#, U32_Code => 16#07#, U64_Code => 16#08#, Sgl => 16#09#, Dbl => 16#0a#, Ext => 16#0b#,
      Complex_Sgl => 16#0c#, Complex_Dbl => 16#0d#, Complex_Ext => 16#0e#, Enum_U8 => 16#15#, Enum_U16 => 16#16#,
      Enum_U32 => 16#17#, Unit_Sgl => 16#19#, Unit_Dbl => 16#1a#, Unit_Ext => 16#1b#, Unit_Complex_Sgl => 16#1c#,
      Unit_Complex_Dbl => 16#1d#, Unit_Complex_Ext => 16#1e#, Boolean_U16 => 16#20#, Boolean_Code => 16#21#,
      String_Code => 16#30#, Path => 16#32#, Picture => 16#33#, C_String => 16#34#, Pascal_String => 16#35#,
      Tag_Code => 16#37#, Sub_String => 16#3f#, Array_Code => 16#40#, Array_Data_Pointer => 16#41#,
      Sub_Array => 16#4f#, Cluster_Code => 16#50#, Variant => 16#53#, Measure_Data => 16#54#,
      Complex_Fixed_Point => 16#5e#, Fixed_Point => 16#5f#, Block => 16#60#, Type_Block => 16#61#,
      Void_Block => 16#62#, Aligned_Block => 16#63#, Repeated_Block => 16#64#, Alignment_Marker => 16#65#,
      Refnum_Code => 16#70#, Set_Code => 16#73#, Map_Code => 16#74#, Ptr => 16#80#, Ptr_To => 16#83#, Function_Code => 16#f0#, Type_Def => 16#f1#,
      Poly_Vi => 16#f2#];

   function Shape_Of (Code : U8) return Shape;

   function Whole_Body (S : Shape) return Boolean is (S not in Tag | Refnum | Func | Other);

   type Refnum_Kind is
     (Generic_Refnum, Data_Log, Lv_Object_Control, Notifier, Queue, User_Event, Class_Instance,
      Data_Value_Reference, Fifo);

   Refnum_Value : constant array (Refnum_Kind) of U32 :=
     [Generic_Refnum => 16#00#, Data_Log => 16#01#, Lv_Object_Control => 16#08#, Notifier => 16#11#, Queue => 16#12#,
      User_Event => 16#19#, Class_Instance => 16#1e#, Data_Value_Reference => 16#20#, Fifo => 16#21#];

   function Has_Clients (Kind : U32) return Boolean;

   Length_At : constant := 0;
   Flags_At : constant := 2;
   Code_At : constant := 3;
   Head_Len : constant := 4;
   Label_Flag : constant U8 := 16#40#;
   Max_Pascal : constant := 255;
   Pool_Count_Len : constant := 4;
   Top_Count_Len : constant := 2;
   Index_Len : constant := 2;
   Count_Len : constant := 2;
   Dimension_Len : constant := 4;
   Word32_Len : constant := 4;
   Unit_Len : constant := 4;
   Tag_Lead_Len : constant := 4;
   Typedef_Parts_At : constant := 8;
   Clients_Present : constant := 1;
   Refnum_Count_At : constant := 2;
   Refnum_Clients_At : constant := 4;
   Event_Registration : constant U32 := 16#17#;
   Auto_Ref : constant U32 := 16#07#;
   Dot_Net : constant U32 := 16#18#;
   Visa : constant U32 := 16#0e#;
   Ivi : constant U32 := 16#0f#;
   User_Defined : constant U32 := 16#14#;
   User_Defined_Tag : constant U32 := 16#15#;
   User_Defined_Tag_Flattened : constant U32 := 16#1d#;
   Control_Flags_At : constant := 0;
   Control_Item_At : constant := 2;
   Control_Len : constant := 4;
   Control_Count_At : constant := 8;
   Control_Parts_At : constant := 12;
   Control_Words : constant := 2;
   Events_Lead_At : constant := 0;
   Events_Count_At : constant := 2;
   Events_Len : constant := 4;
   Event_Len : constant := 8;
   Event_Words : constant := 3;
   Dot_Net_Length_At : constant := 4;
   Dot_Net_Len : constant := 8;
   Auto_Ref_Count_At : constant := 1;
   Auto_Ref_Words_At : constant := 2;
   Auto_Ref_Len : constant := 10;
   Auto_Ref_Entry_Len : constant := 20;
   Auto_Ref_Entry_Words : constant := 5;
   Auto_Ref_Bare_Words : constant := 3;
   Trailer_Flags_At : constant := 0;
   Trailer_Pattern_At : constant := 2;
   Trailer_Len : constant := 4;

   function Pascal_Padded (Len : Big) return Big is (1 + Len + (1 + Len) mod 2) with
     Pre => Len in 0 .. Max_Pascal;

   Root_Class : constant String := "LabVIEW Object";
   Class_Terminator : constant U8 := 0;

   function Is_Root_Class (Data : Byte_Array; At_Offset : Big; Len : Big) return Boolean is
     (Data'First = 0 and then Len = Root_Class'Length
      and then (for all I in 0 .. Len - 1 => Data (At_Offset + I) = Character'Pos (Root_Class (Root_Class'First + Integer (I)))))
   with Pre => Fits (Data'Length, At_Offset, Len);

   type Word_Array is array (Index range <>) of Word_Row;
   subtype Word_Table is Word_Array with Predicate => Word_Table'First = 0;

   type Text_Array is array (Index range <>) of Text_Row;
   subtype Text_Table is Text_Array with Predicate => Text_Table'First = 0;

   type Type_Array is array (Index range <>) of Type_Row;
   subtype Type_Table is Type_Array with Predicate => Type_Table'First = 0;

   type Pool_Array is array (Index range <>) of Type_Pool_Row;
   subtype Pool_Table is Pool_Array with Predicate => Pool_Table'First = 0;

   type Tables is record
      Type_Count      : Length;
      Word_Count      : Length;
      Text_Count      : Length;
      Deviation_Count : Length;
      Pending_Count   : Length;
   end record;

   function Type_Rows_Added (Before : Deviation_Array; After : Deviation_Array; From : Big; To : Big) return Boolean is
     (Before'First = 0 and then After'First = 0 and then Before'Length = After'Length and then From in 0 .. To
       and then To <= After'Length
      and then (for all X in 0 .. From - 1 => After (X) = Before (X))
      and then (for all X in From .. To - 1 => After (X).Rule = Lw.Rules.Code (Lw.Rules.Type_Length)))
   with Ghost;

   type Fault_State is record
      Failed : Boolean;
      At_Pos : Length;
   end record;

   procedure Decode_Run
     (Data : Byte_Array; Base : Big; Props : Properties; Start, Count : Big; Types : in out Type_Array;
      Words : in out Word_Array; Texts : in out Text_Array; Deviations : in out Deviation_Array;
      Pend_Row, Pend_At, Pend_End : in out U32_Array; Counts : in out Tables; Finish : out Big; Fault : out Fault_State;
      State : in out Status)
   with
     Pre  => Data'First = 0 and then Types'First = 0 and then Words'First = 0 and then Texts'First = 0
       and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0 and then Base in 0 .. U32_Last and then Data'Length <= U32_Last - Base
       and then Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Counts.Pending_Count <= Pend_Row'Length and then Pend_At'Length = Pend_Row'Length
       and then Pend_End'Length = Pend_Row'Length,
     Post => Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Counts.Pending_Count <= Pend_Row'Length and then Finish in 0 .. Data'Length
       and then Type_Rows_Added (Deviations'Old, Deviations, Counts'Old.Deviation_Count, Counts.Deviation_Count)
       and then Fault.At_Pos <= Data'Length;

   procedure Decode_Bases
     (Data : Byte_Array; Base : Big; Props : Properties; Types : in out Type_Array; Words : in out Word_Array;
      Texts : in out Text_Array; Deviations : in out Deviation_Array; Pend_Row, Pend_At, Pend_End : in out U32_Array;
      Counts : in out Tables; Fault : out Fault_State; State : in out Status)
   with
     Pre  => Data'First = 0 and then Types'First = 0 and then Words'First = 0 and then Texts'First = 0
       and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0 and then Base in 0 .. U32_Last and then Data'Length <= U32_Last - Base
       and then Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Counts.Pending_Count <= Pend_Row'Length and then Pend_At'Length = Pend_Row'Length
       and then Pend_End'Length = Pend_Row'Length,
     Post => Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Counts.Pending_Count <= Pend_Row'Length
       and then Type_Rows_Added (Deviations'Old, Deviations, Counts'Old.Deviation_Count, Counts.Deviation_Count)
       and then Fault.At_Pos <= Data'Length;

   procedure Decode_Top
     (Data : Byte_Array; At_Top : Big; Words : in out Word_Array; Counts : in out Tables;
      First, Count, Finish : out Big; Fault : out Boolean; State : in out Status)
   with
     Pre  => Data'First = 0 and then Words'First = 0 and then Counts.Word_Count <= Words'Length and then At_Top >= 0,
     Post => Counts.Word_Count <= Words'Length and then Finish >= 0
       and then Counts.Type_Count = Counts'Old.Type_Count and then Counts.Text_Count = Counts'Old.Text_Count
       and then Counts.Deviation_Count = Counts'Old.Deviation_Count
       and then Counts.Pending_Count = Counts'Old.Pending_Count
       and then (if not Fault and then State = Ok then First in 0 .. U32_Last and then Count in 0 .. U32_Last);

   procedure Decode_Pool
     (Data : Byte_Array; Base : Big; Section : U32; Form : Grammar; Types : in out Type_Array;
      Words : in out Word_Array; Texts : in out Text_Array; Deviations : in out Deviation_Array;
      Pend_Row, Pend_At, Pend_End : in out U32_Array; Counts : in out Tables; Pool : out Type_Pool_Row;
      Fault : out Boolean; State : in out Status)
   with
     Pre  => Data'First = 0 and then Types'First = 0 and then Words'First = 0 and then Texts'First = 0
       and then Deviations'First = 0 and then Pend_Row'First = 0 and then Pend_At'First = 0
       and then Pend_End'First = 0 and then Base in 0 .. U32_Last and then Data'Length <= U32_Last - Base
       and then Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Counts.Pending_Count <= Pend_Row'Length and then Pend_At'Length = Pend_Row'Length
       and then Pend_End'Length = Pend_Row'Length,
     Post => Counts.Type_Count <= Types'Length and then Counts.Word_Count <= Words'Length
       and then Counts.Text_Count <= Texts'Length and then Counts.Deviation_Count <= Deviations'Length
       and then Counts.Pending_Count <= Pend_Row'Length
       and then Type_Rows_Added (Deviations'Old, Deviations, Counts'Old.Deviation_Count, Counts.Deviation_Count);

   function Frames_Pool (Data : Byte_Array) return Boolean with
     Pre => Data'First = 0;

end Lw.Types;
