package com.abhinavgpt.server.controller;

import com.abhinavgpt.server.dto.InvoiceEntry;
import com.abhinavgpt.server.dto.InvoicePage;
import com.abhinavgpt.server.dto.InvoiceRequest;
import com.abhinavgpt.server.dto.InvoiceState;
import com.abhinavgpt.server.dto.InvoiceTotal;
import com.abhinavgpt.server.service.InvoiceService;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.List;

@RestController
@RequestMapping("/api/invoices")
public class InvoiceController {

    private final InvoiceService invoices;

    public InvoiceController(InvoiceService invoices) {
        this.invoices = invoices;
    }

    @GetMapping
    public List<InvoiceEntry> list(@RequestParam(required = false) LocalDate today) {
        return invoices.list(orNow(today));
    }

    @GetMapping("/summary")
    public List<InvoiceTotal> summary(@RequestParam(required = false) LocalDate today) {
        return invoices.summary(orNow(today));
    }

    @GetMapping("/{id}/page")
    public InvoicePage page(@PathVariable long id) {
        return new InvoicePage(invoices.page(id));
    }

    @PostMapping
    public InvoiceEntry create(@RequestBody InvoiceRequest request, @RequestParam(required = false) LocalDate today) {
        return invoices.create(request, orNow(today), ZoneId.systemDefault(), Instant.now());
    }

    @PutMapping("/{id}")
    public InvoiceEntry update(@PathVariable long id, @RequestBody InvoiceState state, @RequestParam(required = false) LocalDate today) {
        return invoices.update(id, state, orNow(today), Instant.now());
    }

    @DeleteMapping("/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void delete(@PathVariable long id) {
        invoices.delete(id, Instant.now());
    }

    /** The app knows the day start, so its day can differ from the calendar day. */
    private static LocalDate orNow(LocalDate today) {
        return today == null ? LocalDate.now() : today;
    }
}
