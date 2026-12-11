with Lw.Spans;

package body Lw.Graph_Query is

   function Trimmed (Pool : Byte_Array; S : Span) return Span is
   begin
      if not Label_In (Pool, S) then
         return Empty;
      end if;
      return Lw.Spans.Trimmed (Pool, S);
   end Trimmed;

end Lw.Graph_Query;
