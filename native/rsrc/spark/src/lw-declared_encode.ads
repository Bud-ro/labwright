with Lw.Rows;       use Lw.Rows;
with Lw.Store;      use Lw.Store;
with Lw.Types;      use Lw.Types;
with Lw.Type_Write; use Lw.Type_Write;

package Lw.Declared_Encode with
  Always_Terminates
is

   procedure Encode
     (T          : Table_Id;
      Row        : Big;
      Pool       : Bytes;
      Words      : Word_Table;
      Texts      : Text_Table;
      Store      : Bytes;
      Where      : Lw.Words;
      Types      : Type_Table;
      Deviations : Deviation_Table;
      Type_Dev   : Lw.Words;
      Pools      : Pool_Table;
      Base       : Big;
      Target     : in out Bytes;
      Marks      : in out Extent_Table;
      S          : in out Sink)
   with
     Pre  => Sound (S, Marks) and then Laid_Out (Store'Length, Where),
     Post => Sound (S, Marks) and then S.Writing = S'Old.Writing and then S.Recording = S'Old.Recording;

end Lw.Declared_Encode;
