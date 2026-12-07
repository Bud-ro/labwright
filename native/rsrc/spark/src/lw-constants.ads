with Lw.Rows;            use Lw.Rows;
with Lw.Types;           use Lw.Types;
with Lw.Table_Rows;      use Lw.Table_Rows;
with Lw.Graph_Work;      use Lw.Graph_Work;

package Lw.Constants with
  Pure,
  Always_Terminates
is

   type Constant_Counts is record
      Rows   : Length;
      Dims   : Length;
      Parts  : Length;
      Failed : Boolean;
   end record;

   procedure Build
     (Records    : Record_Array;
      Pool       : Byte_Array;
      Objects    : Object_Row_Array;
      Facts      : Facts_Array;
      Types      : Type_Array;
      Words      : Word_Array;
      Pools      : Pool_Array;
      Elements   : in out Constant_Row_Array;
      Dims       : in out Word_Array;
      Parts      : in out Text_Array;
      Rows       : in out Constant_Row_Array;
      Dims_Out   : in out Word_Array;
      Parts_Out  : in out Text_Array;
      Parts_Base : Length;
      N          : out Constant_Counts)
   with
     Pre  => Records'First = 0 and then Types'First = 0 and then Words'First = 0 and then Pool'First = 0
       and then Objects'First = 0 and then Facts'First = 0
       and then Facts'Length = Objects'Length and then Elements'First = 0 and then Dims'First = 0
       and then Parts'First = 0 and then Rows'First = 0 and then Dims_Out'First = 0 and then Parts_Out'First = 0,
     Post => N.Rows <= Rows'Length and then N.Dims <= Dims_Out'Length and then N.Parts <= Parts_Out'Length;

   function Valid_Items (Pool : Byte_Array; At_Offset : Big; Len : Big) return Boolean with
     Pre => Pool'First = 0 and then Fits (Pool'Length, At_Offset, Len);

end Lw.Constants;
