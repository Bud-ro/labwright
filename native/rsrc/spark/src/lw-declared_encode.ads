with Lw.Rows;       use Lw.Rows;
with Lw.Store;      use Lw.Store;
with Lw.Types;      use Lw.Types;
with Lw.Type_Write; use Lw.Type_Write;

package Lw.Declared_Encode with
  Always_Terminates
is

   procedure Encode
     (T : Table_Id; Row : Big; Pool : Byte_Array; Words : Word_Array; Texts : Text_Array; Store : Byte_Array;
      Where : Region_Map; Types : Type_Array; Deviations : Deviation_Array; Type_Dev : U32_Array; Pools : Pool_Array;
      Records : Record_Array; Items : Item_Array; Open_Scopes : in out U32_Array; Base : Big;
      Target : in out Byte_Array; Marks : in out Extent_Array; S : in out Sink)
   with
     Pre  => Pool'First = 0 and then Words'First = 0 and then Texts'First = 0 and then Store'First = 0
       and then Types'First = 0 and then Deviations'First = 0 and then Type_Dev'First = 0 and then Pools'First = 0
       and then Records'First = 0 and then Items'First = 0 and then Open_Scopes'First = 0 and then Target'First = 0
       and then Sound (S, Marks),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording;

end Lw.Declared_Encode;
