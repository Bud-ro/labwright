with Lw.Rows;       use Lw.Rows;
with Lw.Types;      use Lw.Types;
with Lw.Table_Rows; use Lw.Table_Rows;
with Lw.Graph_Work; use Lw.Graph_Work;
with Lw.Graph_Refs; use Lw.Graph_Refs;

package Lw.Controls with
  Pure,
  Always_Terminates
is

   type Control_Counts is record
      Rows   : Length;
      Items  : Length;
      Typed  : Length;
      Failed : Boolean;
   end record;

   procedure Build
     (Records    : Record_Array;
      Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Ref_Rows   : U32_Array;
      References : Reference_Row_Array;
      Key        : U64_Array;
      Order      : U32_Array;
      Rows       : in out Control_Row_Array;
      Items      : in out Text_Array;
      Typed      : in out U32_Array;
      N          : out Control_Counts)
   with
     Pre  => Records'First = 0 and then Ref_Rows'First = 0 and then Key'First = 0 and then Order'First = 0
       and then Pool'First = 0 and then Linked (Objects, Facts, Ref_Rows, References, Key, Order)
       and then Rows'First = 0 and then Items'First = 0 and then Typed'First = 0,
     Post => N.Rows <= Rows'Length and then N.Items <= Items'Length and then N.Typed <= Typed'Length;

end Lw.Controls;
