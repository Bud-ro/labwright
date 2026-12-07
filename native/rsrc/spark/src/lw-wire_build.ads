with Lw.Rows;       use Lw.Rows;
with Lw.Table_Rows; use Lw.Table_Rows;
with Lw.Graph_Work; use Lw.Graph_Work;
with Lw.Graph_Refs; use Lw.Graph_Refs;
with Lw.Node_Work;  use Lw.Node_Work;
with Lw.Wire_Work;  use Lw.Wire_Work;

package Lw.Wire_Build with
  Pure,
  Always_Terminates
is

   type Wire_State is record
      Wires  : Length;
      Ends   : Length;
      Nodes  : Length;
      Failed : Boolean;
   end record;

   function Room
     (S : Wire_State; Wires : Wire_Row_Array; Ends : Wire_End_Row_Array; Paths : Path_Array; Nodes : Path_Node_Array)
      return Boolean
   is (Wires'First = 0 and then Ends'First = 0 and then Paths'First = 0 and then Nodes'First = 0
       and then Paths'Length = Wires'Length and then S.Wires <= Wires'Length and then S.Ends <= Ends'Length
       and then S.Nodes <= Nodes'Length);

   subtype Word_Buffer is Byte_Array (0 .. 3);

   type Table_Source is (No_Table, Pool_Table, Buffer_Table);

   type Table_Place is record
      Source : Table_Source;
      Base   : Big;
      Len    : Big;
   end record;

   procedure Table_Of (Records : Record_Array; Pool : Byte_Array; Row : U32; Buf : out Word_Buffer; T : out Table_Place)
   with
     Pre  => Records'First = 0 and then Pool'First = 0,
     Post => (case T.Source is
                when No_Table => True,
                when Pool_Table => Fits (Pool'Length, T.Base, T.Len),
                when Buffer_Table => Fits (Buf'Length, T.Base, T.Len));

   procedure Array_Dims (Kind : U32; Known : out Boolean; Dims : out U32);

   procedure Build
     (Records    : Record_Array;
      Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Attach_Of  : U32_Array;
      Predates   : Boolean;
      Slots      : Slot_Array;
      Wires      : in out Wire_Row_Array;
      Ends       : in out Wire_End_Row_Array;
      Paths      : in out Path_Array;
      Nodes      : in out Path_Node_Array;
      Wire_Of    : in out U32_Array;
      S          : out Wire_State)
   with
     Pre  => Records'First = 0 and then Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0 and then Wire_Of'First = 0 and then Pool'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order)
       and then Attach_Of'First = 0 and then Attach_Of'Length = Objects'Length and then Slots'First = 0
       and then Slots'Length = Objects'Length and then Wires'First = 0 and then Ends'First = 0
       and then Paths'First = 0 and then Paths'Length = Wires'Length and then Nodes'First = 0
       and then Wire_Of'Length = Objects'Length,
     Post => Room (S, Wires, Ends, Paths, Nodes);

end Lw.Wire_Build;
