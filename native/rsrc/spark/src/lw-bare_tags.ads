with Lw.Rows;            use Lw.Rows;
with Lw.Store;           use Lw.Store;
with Lw.Types;           use Lw.Types;
with Lw.Flattened;       use Lw.Flattened;
with Lw.Declared_Decode; use Lw.Declared_Decode;

package Lw.Bare_Tags with
  Always_Terminates
is

   type Tag_Context is record
      Base    : Length;
      Section : U32;
      Diagram : Boolean;
      Version : U32;
   end record;

   procedure Decode
     (Data       : Bytes;
      Pool       : Bytes;
      T          : Tag_Context;
      Types      : in out Type_Table;
      Words      : in out Word_Table;
      Texts      : in out Text_Table;
      Deviations : in out Deviation_Table;
      Pend_Row   : in out Lw.Words;
      Pend_At    : in out Lw.Words;
      Pend_End   : in out Lw.Words;
      Counts     : in out Tables;
      Steps      : in out Step_Count;
      Store      : in out Bytes;
      Where      : in out Region_Map;
      Row        : out Big;
      Result     : out Outcome)
   with
     Pre  => Data'Length <= U32_Last - T.Base
       and then Fits_Tables (Counts, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End),
     Post => Fits_Tables (Counts, Types, Words, Texts, Deviations, Pend_Row, Pend_At, Pend_End);

end Lw.Bare_Tags;
