with Lw.Table_Rows;  use Lw.Table_Rows;
with Lw.Graph_Work;  use Lw.Graph_Work;
with Lw.Graph_Query; use Lw.Graph_Query;
with Lw.Graph_Refs;  use Lw.Graph_Refs;
with Lw.Node_Work;   use Lw.Node_Work;

package Lw.Node_Query with
  Pure,
  Always_Terminates
is

   function Slotted (Objects : Object_Row_Array; Slots : Slot_Array) return Boolean is
     (Objects'First = 0 and then Slots'First = 0 and then Slots'Length = Objects'Length);

   function Role_For (Class : U16) return U8;

   function Has_Role (Class : U16) return Boolean is (Role_For (Class) /= No_Role);

   function Is_Sub_Vi_Call (Class : U16) return Boolean;

   function Auto_Indexes (Objects : Object_Row_Array; R : Big) return Boolean with
     Pre => Has_Row (Objects, R);

   function Is_Sink
     (Objects : Object_Row_Array; Facts : Facts_Array; Ref_Rows : U32_Array; References : Reference_Row_Array;
      Key     : U64_Array; Order : U32_Array; E : Big) return Boolean
   with
     Pre => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order) and then Has_Row (Objects, E);

   function Frame_Above (Objects : Object_Row_Array; Slots : Slot_Array; R : Big) return U32 with
     Pre => Slotted (Objects, Slots) and then Has_Row (Objects, R);

   function Inside_Of (Objects : Object_Row_Array; Slots : Slot_Array; R : Big) return U32 with
     Pre => Slotted (Objects, Slots) and then Has_Row (Objects, R);

   function Inner
     (Objects : Object_Row_Array; Slots : Slot_Array; Frames : Frame_Row_Array; Structure : Big; H : Big)
      return Boolean
   with
     Pre => Slotted (Objects, Slots) and then Has_Row (Objects, Structure) and then Has_Row (Objects, H)
       and then Frames'First = 0;

   function Belongs (Objects : Object_Row_Array; Structure : Big; Rec : Big) return Boolean with
     Pre => Has_Row (Objects, Rec);

   function Right_Partner
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Slots      : Slot_Array;
      Rec        : Big) return Maybe_Row
   with
     Pre  => Ref_Rows'First = 0 and then Slotted (Objects, Slots) and then Facts'First = 0 and then Facts'Length = Objects'Length
       and then References'First = 0 and then Has_Row (Objects, Rec),
     Post => Right_Partner'Result = No_Row or else Has_Row (Objects, Right_Partner'Result);

   function Record_Box (Objects : Object_Row_Array; Facts : Facts_Array; Rec : Big) return Maybe_Rect with
     Pre => Has_Row (Objects, Rec) and then Facts'First = 0 and then Facts'Length = Objects'Length;

   function Listed (List : U32_Array; N : Length; M : U32) return Boolean is
     (List'First = 0 and then (for some K in 0 .. N - 1 => List (K) = M))
   with Pre => N <= List'Length;

   procedure Holders
     (Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Rec        : Big;
      List       : in out U32_Array;
      N          : out Length)
   with
     Pre  => Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then List'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order) and then Has_Row (Objects, Rec)
       and then List'Length = Objects'Length,
     Post => N <= List'Length;

   function Row_In (Objects : Object_Row_Array; V : U32) return Maybe_Row with
     Post => Row_In'Result = No_Row or else Has_Row (Objects, Row_In'Result);

   function Entry_Row (Objects : Object_Row_Array; List : U32_Array; K : Big) return Maybe_Row with
     Pre  => List'First = 0 and then K in List'Range,
     Post => Entry_Row'Result = No_Row or else Has_Row (Objects, Entry_Row'Result);

end Lw.Node_Query;
